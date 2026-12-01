from datetime import UTC, datetime
from uuid import uuid4

import pytest
from pydantic import ValidationError

from app.domain.exercises import EXERCISES
from app.schemas.exercise_executions import ExerciseExecutionFinish, ExerciseExecutionStart


def test_catalog_has_ten_flutter_ids_and_keeps_legacy_durations():
    catalog = {item.id: item.duration_seconds for item in EXERCISES}
    assert catalog == {
        "breathing": 120,
        "meditation": 300,
        "sensory": 180,
        "mentalDump": 180,
        "stretch": 180,
        "walk": 600,
        "emotion": 60,
        "situation": 180,
        "screenBreak": 300,
        "environment": 300,
        "breathing-60": 60,
        "pause-30": 30,
    }


@pytest.mark.parametrize(
    "change",
    [
        {"effective_seconds": True},
        {"effective_seconds": None},
        {"effective_seconds": -1},
        {"effective_seconds": 86401},
        {"status": "accepted"},
        {"status": "active"},
        {"note": "private"},
        {"result": {"note": "private"}},
        {"result": {"perceived_helpfulness": 0}},
        {"result": {"perceived_helpfulness": True}},
        {"ended_at": "2026-11-10T00:00:00"},
    ],
)
def test_finish_forbids_private_text_coercions_and_invalid_results(change):
    values = {
        "client_finish_id": uuid4(),
        "status": "completed",
        "effective_seconds": 5,
        "ended_at": datetime.now(UTC),
        **change,
    }
    with pytest.raises(ValidationError):
        ExerciseExecutionFinish.model_validate(values)


def test_start_rejects_unknown_exercise_and_accepts_structured_result():
    with pytest.raises(ValidationError):
        ExerciseExecutionStart(exercise_id="invented", started_at=datetime.now(UTC))
    result = ExerciseExecutionFinish.model_validate(
        {
            "client_finish_id": uuid4(),
            "status": "completed",
            "effective_seconds": 0,
            "ended_at": datetime.now(UTC),
            "result": {"perceived_helpfulness": 4},
        }
    )
    assert result.result.perceived_helpfulness == 4
