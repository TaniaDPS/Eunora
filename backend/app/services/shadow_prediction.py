"""Best-effort inference after the usage HTTP response, with a separate transaction."""

from __future__ import annotations

import logging
import math
from datetime import UTC, datetime
from typing import TYPE_CHECKING, Protocol
from uuid import UUID

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession, async_sessionmaker
from starlette.concurrency import run_in_threadpool

from app.core.config import settings
from app.db.session import AsyncSessionFactory
from app.ml.acceptance import utc
from app.ml.dataset import FeatureValue
from app.models import (
    AcceptanceShadow,
    AnonymousProfile,
    ConsentEvent,
    DeletionReceipt,
    Intervention,
)
from app.services.consents import acceptance_notice_versions, acceptance_privacy_restriction
from app.services.shadow_evidence import authorized_evidence

if TYPE_CHECKING:
    from app.ml.shadow_artifact import ShadowRelease

logger = logging.getLogger(__name__)


class AcceptanceScorer(Protocol):
    @property
    def version(self) -> str: ...

    @property
    def release(self) -> ShadowRelease: ...

    def probability(self, features: dict[str, FeatureValue]) -> float: ...


async def _release_is_current(db: AsyncSession, release: ShadowRelease, now: datetime) -> bool:
    if (
        not release.reviewed_at <= now < release.expires_at
        or release.consent_notice_versions != acceptance_notice_versions(accumulated_features=True)
    ):
        return False
    restrictions = (
        select(ConsentEvent.occurred_at)
        .where(ConsentEvent.occurred_at >= release.reviewed_at, acceptance_privacy_restriction())
        .union_all(
            select(DeletionReceipt.completed_at).where(
                DeletionReceipt.completed_at >= release.reviewed_at,
                DeletionReceipt.subject_digest.is_not(None),
            )
        )
    )
    return await db.scalar(restrictions.limit(1)) is None


async def persist_prediction(
    factory: async_sessionmaker[AsyncSession],
    profile_id: UUID,
    intervention_id: UUID,
    model: AcceptanceScorer,
) -> None:
    try:
        now = datetime.now(UTC)
        async with factory() as db:
            row = await db.get(AcceptanceShadow, intervention_id)
            if (
                row is None
                or row.profile_id != profile_id
                or row.probability is not None
                or utc(row.captured_at) < model.release.reviewed_at
                or not await _release_is_current(db, model.release, now)
            ):
                return
            evidence = await authorized_evidence(db, row, now)
        if evidence is None:
            return
        probability = await run_in_threadpool(model.probability, evidence.predictors())
        if not math.isfinite(probability) or not 0.0 <= probability <= 1.0:
            return

        async with factory() as db, db.begin():
            owner = await db.scalar(
                select(AnonymousProfile.id)
                .where(AnonymousProfile.id == profile_id)
                .with_for_update()
            )
            if owner is None:
                return
            result = (
                await db.execute(
                    select(AcceptanceShadow, Intervention)
                    .join(Intervention, Intervention.id == AcceptanceShadow.intervention_id)
                    .where(
                        AcceptanceShadow.intervention_id == intervention_id,
                        AcceptanceShadow.profile_id == profile_id,
                        AcceptanceShadow.probability.is_(None),
                        Intervention.responded_at.is_(None),
                    )
                    .with_for_update()
                )
            ).one_or_none()
            if result is None:
                return
            row, _ = result
            now = datetime.now(UTC)
            if (
                await _release_is_current(db, model.release, now)
                and await authorized_evidence(db, row, now) == evidence
            ):
                row.probability = probability
                row.model_version = model.version
                row.predicted_at = now
    except Exception:
        logger.warning("Acceptance shadow prediction could not be saved")


async def predict_after_response(profile_id: UUID, intervention_id: UUID) -> None:
    if not settings.ml_shadow_enabled:
        return
    directory, digest = settings.ml_shadow_model_dir, settings.ml_shadow_release_sha256
    if directory is not None and digest is not None:
        from app.ml.shadow_artifact import cached_shadow_model

        model = await run_in_threadpool(cached_shadow_model, directory, digest)
        if model is not None:
            await persist_prediction(AsyncSessionFactory, profile_id, intervention_id, model)
