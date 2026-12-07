from datetime import UTC, datetime, timedelta
from typing import cast
from uuid import UUID

from sqlalchemy import and_, delete, func, or_, select
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy.orm import aliased
from sqlalchemy.sql.elements import ColumnElement

from app.core.config import settings
from app.core.errors import AppError, ConflictError, NotFoundError
from app.domain.enums import ConsentAction, ConsentType
from app.models import AcceptanceShadow, AnonymousProfile, ConsentEvent
from app.schemas.mvp import ConsentEventCreate, ConsentStateRead


def current_notice_version(consent_type: ConsentType) -> str:
    return {
        ConsentType.PRIVACY_NOTICE: settings.privacy_notice_version,
        ConsentType.USAGE_METRICS_PROCESSING: settings.usage_metrics_notice_version,
        ConsentType.MODEL_TRAINING: settings.model_training_notice_version,
        ConsentType.WELLBEING_HISTORY: settings.wellbeing_notice_version,
    }[consent_type]


def usage_metrics_notice_versions() -> tuple[str, str]:
    """Both scopes authorize focus; only the second authorizes general capture."""
    return settings.usage_metrics_notice_version, settings.usage_metrics_general_notice_version


def acceptance_notice_versions(*, accumulated_features: bool = False) -> dict[str, str]:
    versions = {
        kind.value: current_notice_version(kind)
        for kind in (ConsentType.USAGE_METRICS_PROCESSING, ConsentType.MODEL_TRAINING)
    }
    if accumulated_features:
        versions["usage_metrics_general"] = settings.usage_metrics_general_notice_version
    return versions


def acceptance_privacy_restriction() -> ColumnElement[bool]:
    """Either consent is revoked, or an expanded grant is replaced by a narrower one."""
    expanded = aliased(ConsentEvent)
    return or_(
        and_(
            ConsentEvent.consent_type.in_(
                (ConsentType.USAGE_METRICS_PROCESSING, ConsentType.MODEL_TRAINING)
            ),
            ConsentEvent.action == ConsentAction.REVOKED,
        ),
        and_(
            ConsentEvent.consent_type == ConsentType.USAGE_METRICS_PROCESSING,
            ConsentEvent.action == ConsentAction.GRANTED,
            ConsentEvent.notice_version != settings.usage_metrics_general_notice_version,
            select(expanded.id)
            .where(
                expanded.profile_id == ConsentEvent.profile_id,
                expanded.consent_type == ConsentType.USAGE_METRICS_PROCESSING,
                expanded.action == ConsentAction.GRANTED,
                expanded.notice_version == settings.usage_metrics_general_notice_version,
                expanded.occurred_at < ConsentEvent.occurred_at,
            )
            .exists(),
        ),
    )


def shadow_notice_is_current() -> ColumnElement[bool]:
    return and_(
        AcceptanceShadow.training_notice_version == settings.model_training_notice_version,
        or_(
            and_(
                AcceptanceShadow.context_type == "general_usage_v1",
                AcceptanceShadow.usage_notice_version
                == settings.usage_metrics_general_notice_version,
            ),
            and_(
                AcceptanceShadow.context_type == "focus_session",
                AcceptanceShadow.usage_notice_version.in_(usage_metrics_notice_versions()),
            ),
        ),
    )


def validate_notice_version(consent_type: ConsentType, notice_version: str) -> None:
    versions = (
        usage_metrics_notice_versions()
        if consent_type == ConsentType.USAGE_METRICS_PROCESSING
        else (current_notice_version(consent_type),)
    )
    if notice_version not in versions:
        raise AppError(
            409,
            "consent_version_mismatch",
            "The submitted notice version is not current",
        )


async def record_consent_event(
    db: AsyncSession, profile_id: UUID, payload: ConsentEventCreate
) -> ConsentEvent:
    if payload.client_event_id is None and payload.action != ConsentAction.REVOKED:
        validate_notice_version(payload.consent_type, payload.notice_version)
    # Older clients copy the required version from the server even when their
    # displayed notice is outdated. Require an explicit, client-bundled version
    # for wellbeing and expanded usage grants, including idempotent requests. Revocations
    # remain available to old clients. This is a compatibility guard, not attestation.
    if (
        (
            payload.consent_type == ConsentType.WELLBEING_HISTORY
            or (
                payload.consent_type == ConsentType.USAGE_METRICS_PROCESSING
                and payload.notice_version == settings.usage_metrics_general_notice_version
            )
        )
        and payload.action == ConsentAction.GRANTED
        and payload.presented_notice_version != payload.notice_version
    ):
        raise AppError(
            409,
            "consent_version_mismatch",
            "The submitted notice version is not current",
        )
    # Serialize writes across API workers until commit or rollback, including the
    # first event of a type (where there is no consent row to lock yet).
    locked_profile_id = await db.scalar(
        select(AnonymousProfile.id).where(AnonymousProfile.id == profile_id).with_for_update()
    )
    if locked_profile_id is None:
        raise NotFoundError("Profile")

    if payload.client_event_id is not None:
        previous = await db.scalar(
            select(ConsentEvent).where(
                ConsentEvent.profile_id == profile_id,
                ConsentEvent.client_event_id == payload.client_event_id,
            )
        )
        if previous is not None:
            if any(
                getattr(previous, key) != value
                for key, value in payload.model_dump(
                    exclude={"client_event_id", "presented_notice_version"}
                ).items()
            ):
                raise ConflictError("client_event_id was already used with different content")
            # Replaying an old grant after a revocation must never grant again.
            return previous
    if payload.client_event_id is not None and payload.action != ConsentAction.REVOKED:
        validate_notice_version(payload.consent_type, payload.notice_version)

    latest = await latest_consent_event(db, profile_id, payload.consent_type)
    occurred_at = datetime.now(UTC)
    if latest is not None:
        # SQLite can strip tzinfo from UTC values in tests.
        latest_at = latest.occurred_at
        if latest_at.tzinfo is None:
            latest_at = latest_at.replace(tzinfo=UTC)
        else:
            latest_at = latest_at.astimezone(UTC)
        if occurred_at <= latest_at:
            occurred_at = latest_at + timedelta(microseconds=1)

    event = ConsentEvent(
        profile_id=profile_id,
        occurred_at=occurred_at,
        **payload.model_dump(exclude={"presented_notice_version"}),
    )
    db.add(event)
    if payload.consent_type in (ConsentType.USAGE_METRICS_PROCESSING, ConsentType.MODEL_TRAINING):
        shadow = delete(AcceptanceShadow).where(AcceptanceShadow.profile_id == profile_id)
        if payload.action != ConsentAction.GRANTED:
            await db.execute(shadow)
        elif (
            payload.consent_type == ConsentType.USAGE_METRICS_PROCESSING
            and payload.notice_version != settings.usage_metrics_general_notice_version
        ):
            await db.execute(shadow.where(AcceptanceShadow.context_type == "general_usage_v1"))
    await db.commit()
    await db.refresh(event)
    return event


def _event_is_current(event: ConsentEvent | None, required_version: str) -> bool:
    return event is not None and event.notice_version == required_version


def _event_is_active(
    event: ConsentEvent | None, consent_type: ConsentType, required_version: str
) -> bool:
    if event is None or not _event_is_current(event, required_version):
        return False
    active_action = (
        ConsentAction.ACKNOWLEDGED
        if consent_type == ConsentType.PRIVACY_NOTICE
        else ConsentAction.GRANTED
    )
    return event.action == active_action


async def latest_consent_event(
    db: AsyncSession, profile_id: UUID, consent_type: ConsentType, *, as_of: datetime | None = None
) -> ConsentEvent | None:
    statement = select(ConsentEvent).where(
        ConsentEvent.profile_id == profile_id,
        ConsentEvent.consent_type == consent_type,
    )
    if as_of is not None:
        statement = statement.where(ConsentEvent.occurred_at <= as_of)
    return cast(
        ConsentEvent | None,
        await db.scalar(
            statement.order_by(ConsentEvent.occurred_at.desc(), ConsentEvent.id.desc())
            .limit(1)
            .execution_options(populate_existing=True)
        ),
    )


def resolve_consent_state(
    event: ConsentEvent | None, consent_type: ConsentType, *, required_version: str | None = None
) -> ConsentStateRead:
    """Resolve current or historical events with the same versioned policy."""
    required = (
        current_notice_version(consent_type) if required_version is None else required_version
    )
    # Keep old clients' focus authorization/currentness intact. A client which
    # already granted the expanded notice sees that exact version; copying it
    # back without the bundled presented version cannot grant it again.
    # Explicit required_version (e.g. BE-6) retains its exact historical policy.
    if (
        required_version is None
        and consent_type == ConsentType.USAGE_METRICS_PROCESSING
        and event is not None
        and event.notice_version == settings.usage_metrics_general_notice_version
    ):
        required = settings.usage_metrics_general_notice_version
    return ConsentStateRead(
        consent_type=consent_type,
        is_active=_event_is_active(event, consent_type, required),
        last_action=event.action if event is not None else None,
        notice_version=event.notice_version if event is not None else None,
        occurred_at=event.occurred_at if event is not None else None,
        required_notice_version=required,
        is_current=_event_is_current(event, required),
    )


async def consent_is_active(db: AsyncSession, profile_id: UUID, consent_type: ConsentType) -> bool:
    event = await latest_consent_event(db, profile_id, consent_type)
    return resolve_consent_state(event, consent_type).is_active


async def require_usage_metrics_consent(db: AsyncSession, profile_id: UUID) -> None:
    if not await consent_is_active(db, profile_id, ConsentType.USAGE_METRICS_PROCESSING):
        raise AppError(
            403,
            "usage_metrics_consent_required",
            "Active consent is required to process usage metrics",
        )


async def current_consent_states(db: AsyncSession, profile_id: UUID) -> list[ConsentStateRead]:
    ranked_events = (
        select(
            ConsentEvent.id,
            func.row_number()
            .over(
                partition_by=ConsentEvent.consent_type,
                order_by=(ConsentEvent.occurred_at.desc(), ConsentEvent.id.desc()),
            )
            .label("position"),
        )
        .where(ConsentEvent.profile_id == profile_id)
        .subquery()
    )
    events = await db.scalars(
        select(ConsentEvent)
        .join(ranked_events, ConsentEvent.id == ranked_events.c.id)
        .where(ranked_events.c.position == 1)
    )
    latest_by_type = {event.consent_type: event for event in events}
    states: list[ConsentStateRead] = []
    for consent_type in ConsentType:
        event = latest_by_type.get(consent_type)
        states.append(resolve_consent_state(event, consent_type))
    return states
