from datetime import UTC, datetime, time, timedelta, timezone

import pytest
from pydantic import ValidationError

from app.models import InterventionPreference
from app.schemas.mvp import InterventionPreferenceUpdate
from app.services.metrics import _time_is_quiet


def test_local_quiet_hours_are_accepted() -> None:
    preference = InterventionPreferenceUpdate(
        quiet_start=time(22, 0),
        quiet_end=time(7, 0),
        time_zone="America/Santiago",
    )

    assert preference.quiet_start == time(22, 0)
    assert preference.quiet_end == time(7, 0)

    assert preference.quiet_start.tzinfo is None
    assert preference.quiet_end.tzinfo is None


@pytest.mark.parametrize("field", ["quiet_start", "quiet_end"])
@pytest.mark.parametrize(
    "offset_value",
    [
        "22:00:00-03:00",
        "22:00:00+03:00",
        "22:00:00+00:00",
        "22:00:00Z",
    ],
)
def test_quiet_hours_reject_offsets(
    field: str,
    offset_value: str,
) -> None:
    payload = {
        "quiet_start": "22:00:00",
        "quiet_end": "07:00:00",
        "time_zone": "America/Santiago",
    }

    payload[field] = offset_value

    with pytest.raises(
        ValidationError,
        match="quiet hours must not include UTC offsets",
    ):
        InterventionPreferenceUpdate.model_validate(payload)


def test_time_zone_determines_local_quiet_period() -> None:
    preference = InterventionPreference(
        quiet_start=time(22, 0),
        quiet_end=time(7, 0),
        time_zone="America/Santiago",
        max_per_24_hours=4,
    )

    # En enero, 01:30 UTC corresponde a las 22:30 del día
    # anterior en Santiago.
    during_quiet = datetime(2026, 1, 15, 1, 30, tzinfo=UTC)

    # Corresponde a las 11:00 en Santiago.
    outside_quiet = datetime(2026, 1, 15, 14, 0, tzinfo=UTC)

    assert _time_is_quiet(during_quiet, preference) is True
    assert _time_is_quiet(outside_quiet, preference) is False


@pytest.mark.parametrize("field", ["quiet_start", "quiet_end"])
def test_invalid_stored_offsets_fail_closed(field: str) -> None:
    preference = InterventionPreference(
        quiet_start=time(22, 0),
        quiet_end=time(7, 0),
        time_zone="UTC",
        max_per_24_hours=4,
    )

    setattr(
        preference,
        field,
        time(22, 0, tzinfo=timezone(timedelta(hours=-3))),
    )

    now = datetime(2026, 10, 24, 12, tzinfo=UTC)

    # Se evita la comparación incompatible y se suprimen intervenciones.
    assert _time_is_quiet(now, preference) is True


@pytest.mark.parametrize("zone", ["Private/Invalid", "", None])
def test_invalid_stored_timezone_suppresses_interventions_without_raising(zone):
    preference = InterventionPreference(
        quiet_start=time(22, 0),
        quiet_end=time(7, 0),
        time_zone=zone,
        max_per_24_hours=4,
    )
    assert _time_is_quiet(datetime(2026, 10, 26, 12, tzinfo=UTC), preference) is True
