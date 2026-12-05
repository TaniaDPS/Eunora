from datetime import UTC, datetime, timedelta
from unittest.mock import AsyncMock, Mock
from uuid import uuid4

import pytest
from pydantic import ValidationError

from app.core.config import settings
from app.core.errors import AppError
from app.domain.enums import ConsentAction, ConsentType
from app.models import ConsentEvent
from app.schemas.mvp import ConsentEventCreate
from app.schemas.wellbeing import WellbeingCheckInCreate, WellbeingCheckInRead
from app.services import consents, wellbeing


@pytest.mark.parametrize(
    "scenario",
    ["none", "later", "revoked", "regranted", "wrong_version", "old_notice", "equal", "earlier"],
)
async def test_capture_consent_must_match_current_grant(monkeypatch, scenario):
    monkeypatch.setattr(settings, "wellbeing_notice_version", "wellbeing-v2")
    captured = datetime.now(UTC) - timedelta(seconds=1)
    grant = captured - timedelta(seconds=1)
    profile = uuid4()
    event = ConsentEvent(
        profile_id=profile,
        consent_type=ConsentType.WELLBEING_HISTORY,
        action=ConsentAction.GRANTED,
        notice_version=settings.wellbeing_notice_version,
        occurred_at=grant,
    )
    proof = grant
    version = settings.wellbeing_notice_version
    if scenario == "none":
        event = None
    elif scenario == "later":
        proof = captured + timedelta(microseconds=1)
        event.occurred_at = proof
    elif scenario == "revoked":
        event.action = ConsentAction.REVOKED
    elif scenario == "regranted":
        event.occurred_at = captured - timedelta(microseconds=1)
    elif scenario == "wrong_version":
        version = "wrong"
    elif scenario == "old_notice":
        event.notice_version = "wellbeing-v1"
    elif scenario == "equal":
        proof = captured
        event.occurred_at = proof
    lock = AsyncMock()
    latest = AsyncMock(return_value=event)
    monkeypatch.setattr(wellbeing, "lock_owner", lock)
    monkeypatch.setattr(wellbeing, "latest_consent_event", latest)
    db = Mock(get=AsyncMock(return_value=None), commit=AsyncMock(), refresh=AsyncMock())
    payload = WellbeingCheckInCreate(
        recorded_at=captured,
        time_zone="UTC",
        mood=4,
        energy=2,
        consent_event_at=proof,
        consent_notice_version=version,
    )
    if scenario in {"equal", "earlier"}:
        row = await wellbeing.save_check_in(db, profile, uuid4(), payload)
        assert row.recorded_at == captured
        assert set(WellbeingCheckInRead.model_fields) == {
            "id",
            "recorded_at",
            "time_zone",
            "mood",
            "energy",
        }
        db.commit.assert_awaited_once()
    else:
        with pytest.raises(AppError) as exc:
            await wellbeing.save_check_in(db, profile, uuid4(), payload)
        assert exc.value.status_code == 403
        db.add.assert_not_called()
        db.commit.assert_not_awaited()
    lock.assert_awaited_once_with(db, profile)
    latest.assert_awaited_once_with(db, profile, ConsentType.WELLBEING_HISTORY)


@pytest.mark.parametrize("missing", ["consent_event_at", "consent_notice_version"])
def test_legacy_payload_without_binding_is_rejected(missing):
    now = datetime.now(UTC)
    body = {
        "recorded_at": now,
        "time_zone": "UTC",
        "mood": 4,
        "energy": 2,
        "consent_event_at": now,
        "consent_notice_version": settings.wellbeing_notice_version,
    }
    body.pop(missing)
    with pytest.raises(ValidationError):
        WellbeingCheckInCreate.model_validate(body)


@pytest.mark.parametrize("presented", [None, "wellbeing-v1", "wellbeing-v3"])
@pytest.mark.parametrize("with_client_id", [False, True])
async def test_incompatible_grant_rejected_before_writes(monkeypatch, presented, with_client_id):
    monkeypatch.setattr(settings, "wellbeing_notice_version", "wellbeing-v2")
    db = Mock(scalar=AsyncMock(), commit=AsyncMock(), refresh=AsyncMock())
    payload = ConsentEventCreate(
        consent_type=ConsentType.WELLBEING_HISTORY,
        action=ConsentAction.GRANTED,
        notice_version="wellbeing-v2",
        presented_notice_version=presented,
        client_event_id=uuid4() if with_client_id else None,
    )
    with pytest.raises(AppError) as exc:
        await consents.record_consent_event(db, uuid4(), payload)
    assert exc.value.status_code == 409
    db.scalar.assert_not_awaited()
    db.add.assert_not_called()
    db.commit.assert_not_awaited()


async def test_compatible_grant_and_legacy_revocation_preserve_event_contract(monkeypatch):
    monkeypatch.setattr(settings, "wellbeing_notice_version", "wellbeing-v2")
    owner = uuid4()
    identifier = uuid4()
    db = Mock(scalar=AsyncMock(), commit=AsyncMock(), refresh=AsyncMock())
    db.scalar.side_effect = [owner, None, None]
    payload = ConsentEventCreate(
        consent_type=ConsentType.WELLBEING_HISTORY,
        action=ConsentAction.GRANTED,
        notice_version="wellbeing-v2",
        presented_notice_version="wellbeing-v2",
        client_event_id=identifier,
    )
    grant = await consents.record_consent_event(db, owner, payload)
    assert grant.notice_version == "wellbeing-v2"
    assert grant.client_event_id == identifier
    assert not hasattr(grant, "presented_notice_version")
    db.add.assert_called_once_with(grant)
    db.commit.assert_awaited_once()

    db.reset_mock()
    db.scalar.side_effect = [owner, grant]
    revoked = await consents.record_consent_event(
        db,
        owner,
        ConsentEventCreate(
            consent_type=ConsentType.WELLBEING_HISTORY,
            action=ConsentAction.REVOKED,
            notice_version="wellbeing-v1",
        ),
    )
    assert revoked.action == ConsentAction.REVOKED
    assert revoked.occurred_at > grant.occurred_at
    db.commit.assert_awaited_once()

    db.reset_mock()
    db.scalar.side_effect = [owner, grant]
    replay = await consents.record_consent_event(db, owner, payload)
    assert replay is grant
    db.add.assert_not_called()
    db.commit.assert_not_awaited()
    assert not consents.resolve_consent_state(revoked, ConsentType.WELLBEING_HISTORY).is_active
