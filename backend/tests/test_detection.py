import math
from dataclasses import replace

import pytest

from app.domain.enums import DetectionContextType
from app.domain.taxonomy import ActivityCategory, CategoryTaxonomyVersion
from app.services.detection import (
    DetectionInput,
    DetectionResult,
    DetectionStrategy,
    RuleBasedDetectionStrategy,
    SafeDetectionStrategy,
)


def strategy() -> RuleBasedDetectionStrategy:
    return RuleBasedDetectionStrategy(
        name="rules",
        version="rules-test",
        minimum_off_task_seconds=300,
        window_share_threshold=0.20,
        planned_share_threshold=0.20,
        minimum_openings=3,
    )


def features() -> DetectionInput:
    return DetectionInput(
        declared_category=ActivityCategory.STUDY,
        observed_category=ActivityCategory.SOCIAL,
        window_duration_seconds=1_200,
        observed_duration_seconds=600,
        planned_duration_seconds=3_600,
        opening_count=4,
        context_type=DetectionContextType.INTENTION,
        context_is_valid=True,
        category_taxonomy_version=CategoryTaxonomyVersion.PROVISIONAL_V1,
    )


def test_study_intention_and_social_activity_can_diverge() -> None:
    result = strategy().evaluate(features())

    assert result.should_intervene is True
    assert result.reason_code == "category_divergence"
    assert 0.0 < result.score <= 1.0


def test_matching_social_categories_do_not_diverge() -> None:
    matching = replace(
        features(),
        declared_category=ActivityCategory.SOCIAL,
        observed_category=ActivityCategory.SOCIAL,
    )

    result = strategy().evaluate(matching)

    assert result.should_intervene is False
    assert result.reason_code == "aligned_category"
    assert result.score == 0.0


def test_changing_only_observed_category_changes_decision() -> None:
    divergent = strategy().evaluate(features())
    aligned = strategy().evaluate(replace(features(), observed_category=ActivityCategory.STUDY))

    assert divergent.should_intervene is True
    assert aligned.should_intervene is False


def test_missing_intention_or_focus_context_is_insufficient() -> None:
    no_context = replace(
        features(),
        declared_category=None,
        planned_duration_seconds=None,
        context_type=DetectionContextType.NONE,
        context_is_valid=False,
    )

    result = strategy().evaluate(no_context)

    assert result.should_intervene is False
    assert result.reason_code == "insufficient_context"
    assert result.score == 0.0


class ReplacementStrategy:
    name = "replacement"
    version = "candidate-test"

    def evaluate(self, _: DetectionInput) -> DetectionResult:
        return DetectionResult(
            should_intervene=False,
            score=0.2,
            reason_code="candidate_decision",
            message="",
            explanation="Candidate implementation used the same contract.",
            strategy_name=self.name,
            strategy_version=self.version,
        )


def evaluate_with(strategy_instance: DetectionStrategy) -> DetectionResult:
    return strategy_instance.evaluate(features())


def test_detection_strategy_can_be_replaced_without_changing_contract() -> None:
    result = evaluate_with(ReplacementStrategy())

    assert result.strategy_name == "replacement"
    assert result.strategy_version == "candidate-test"
    assert result.should_intervene is False
    assert result.score == 0.2
    assert isinstance(result.score, float)
    assert math.isfinite(result.score)


class FailingStrategy:
    name = "unavailable-candidate"
    version = "candidate-test"

    def evaluate(self, _: DetectionInput) -> DetectionResult:
        raise RuntimeError("simulated model outage")


def test_strategy_failure_produces_safe_decision() -> None:
    result = evaluate_with(SafeDetectionStrategy(FailingStrategy()))

    assert result.should_intervene is False
    assert result.reason_code == "strategy_unavailable"
    assert result.score == 0.0
    assert result.strategy_name == "unavailable-candidate"
    assert result.strategy_version == "candidate-test"
    assert result.message == ""


@pytest.mark.parametrize(
    "missing_context",
    [
        replace(features(), context_is_valid=False),
        replace(features(), context_type=DetectionContextType.NONE),
        replace(features(), declared_category=None),
        replace(features(), declared_category=ActivityCategory.UNKNOWN),
        replace(features(), observed_category=ActivityCategory.UNKNOWN),
        replace(features(), window_duration_seconds=0),
        replace(features(), window_duration_seconds=-1),
        replace(features(), planned_duration_seconds=None),
        replace(features(), planned_duration_seconds=0),
        replace(features(), planned_duration_seconds=-1),
    ],
)
def test_insufficient_context_always_has_zero_score(missing_context: DetectionInput) -> None:
    result = strategy().evaluate(missing_context)

    assert result.score == 0.0
    assert result.should_intervene is False
    assert result.reason_code == "insufficient_context"


@pytest.mark.parametrize(
    ("sample", "expected_score"),
    [
        pytest.param(
            replace(features(), observed_duration_seconds=120, opening_count=0),
            0.1,
            id="window-share-dominates",
        ),
        pytest.param(
            replace(
                features(),
                observed_duration_seconds=120,
                planned_duration_seconds=600,
                opening_count=0,
            ),
            0.2,
            id="planned-share-dominates",
        ),
        pytest.param(
            replace(features(), observed_duration_seconds=120, opening_count=1),
            0.3333,
            id="opening-share-dominates",
        ),
    ],
)
def test_score_uses_strongest_signal(sample: DetectionInput, expected_score: float) -> None:
    result = strategy().evaluate(sample)

    assert result.score == expected_score
    assert result.should_intervene is False
    assert result.reason_code == "category_mismatch_below_threshold"


def test_positive_score_below_all_intervention_thresholds() -> None:
    sample = replace(features(), observed_duration_seconds=60, opening_count=0)

    result = strategy().evaluate(sample)

    assert result.score == 0.05
    assert result.should_intervene is False
    assert result.reason_code == "category_mismatch_below_threshold"


def test_negative_internal_signals_are_rejected_with_zero_score() -> None:
    sample = replace(features(), observed_duration_seconds=-600, opening_count=-3)

    result = strategy().evaluate(sample)

    assert result.score == 0.0
    assert isinstance(result.score, float)
    assert math.isfinite(result.score)
    assert 0.0 <= result.score <= 1.0
    assert result.should_intervene is False
    assert result.reason_code == "insufficient_context"


def test_sufficient_divergence_has_positive_unsaturated_score() -> None:
    sample = replace(features(), observed_duration_seconds=360, opening_count=0)

    result = strategy().evaluate(sample)

    assert result.score == 0.3
    assert result.should_intervene is True
    assert result.reason_code == "category_divergence"


def test_maximum_score_does_not_override_minimum_duration() -> None:
    sample = replace(features(), observed_duration_seconds=60, opening_count=3)

    result = strategy().evaluate(sample)

    assert result.score == 1.0
    assert result.should_intervene is False
    assert result.reason_code == "category_mismatch_below_threshold"


@pytest.mark.parametrize(
    "sample",
    [
        pytest.param(
            replace(features(), window_duration_seconds=600, opening_count=0),
            id="window-share-exactly-one",
        ),
        pytest.param(
            replace(features(), planned_duration_seconds=300, opening_count=0),
            id="planned-share-above-one",
        ),
        pytest.param(features(), id="opening-share-above-one"),
    ],
)
def test_score_saturates_at_one(sample: DetectionInput) -> None:
    result = strategy().evaluate(sample)

    assert result.score == 1.0
    assert result.should_intervene is True


@pytest.mark.parametrize(
    ("observed_seconds", "expected_score"),
    [(0, 0.0), (1, 0.0008), (2, 0.0017), (400, 0.3333), (800, 0.6667), (1_200, 1.0)],
)
def test_score_rounding_and_result_are_deterministic(
    observed_seconds: int, expected_score: float
) -> None:
    sample = replace(features(), observed_duration_seconds=observed_seconds, opening_count=0)
    detector = strategy()

    first = detector.evaluate(sample)
    second = detector.evaluate(sample)

    assert first == second
    assert first.score == expected_score
    assert first.strategy_name == detector.name
    assert first.strategy_version == detector.version


@pytest.mark.parametrize("observed_seconds", [0, 1, 59, 299, 300, 600, 1_200])
@pytest.mark.parametrize("opening_count", [None, 0, 1, 3, 10_000])
def test_rules_score_is_a_finite_normalized_float(
    observed_seconds: int, opening_count: int | None
) -> None:
    sample = replace(
        features(), observed_duration_seconds=observed_seconds, opening_count=opening_count
    )

    result = strategy().evaluate(sample)

    assert isinstance(result.score, float)
    assert not math.isnan(result.score)
    assert not math.isinf(result.score)
    assert 0.0 <= result.score <= 1.0


@pytest.mark.parametrize("score", [0.0, 0.2, 1.0])
def test_detection_result_accepts_finite_normalized_scores(score: float) -> None:
    result = replace(evaluate_with(ReplacementStrategy()), score=score)

    assert result.score == score
    assert result.should_intervene is False


@pytest.mark.parametrize("score", [-0.0001, 1.0001, float("nan"), float("inf"), -float("inf")])
def test_detection_result_rejects_scores_outside_contract(score: float) -> None:
    with pytest.raises(ValueError, match="score must be a finite float between 0.0 and 1.0"):
        replace(evaluate_with(ReplacementStrategy()), score=score)


@pytest.mark.parametrize("score", [0, 1, False, True])
def test_detection_result_requires_float_scores(score: int | bool) -> None:
    with pytest.raises(ValueError, match="score must be a finite float between 0.0 and 1.0"):
        replace(evaluate_with(ReplacementStrategy()), score=score)


def test_safe_strategy_preserves_valid_result_and_metadata() -> None:
    replacement = ReplacementStrategy()

    result = evaluate_with(SafeDetectionStrategy(replacement))

    assert result == evaluate_with(replacement)
    assert result.strategy_name == replacement.name
    assert result.strategy_version == replacement.version


class InvalidScoreStrategy(ReplacementStrategy):
    def __init__(self, score: float) -> None:
        self.score = score

    def evaluate(self, sample: DetectionInput) -> DetectionResult:
        return replace(super().evaluate(sample), score=self.score)


@pytest.mark.parametrize("score", [-0.0001, 1.0001, float("nan"), float("inf"), -float("inf")])
def test_invalid_strategy_score_produces_safe_fallback(score: float) -> None:
    replacement = InvalidScoreStrategy(score)

    result = evaluate_with(SafeDetectionStrategy(replacement))

    assert result.score == 0.0
    assert result.should_intervene is False
    assert result.reason_code == "strategy_unavailable"
    assert result.strategy_name == replacement.name
    assert result.strategy_version == replacement.version
    assert result.message == ""


@pytest.mark.parametrize(
    "changes",
    [
        {"observed_duration_seconds": -1},
        {"observed_duration_seconds": 1201},
        {"opening_count": -1},
        {"opening_count": True},
        {"observed_duration_seconds": float("nan")},
        {"observed_duration_seconds": float("inf")},
        {"window_duration_seconds": True},
        {"planned_duration_seconds": 1.5},
        {"opening_count": 10**400},
        {"context_is_valid": 1},
        {"context_type": "invalid"},
        {"declared_category": "private-category"},
        {"category_taxonomy_version": "unsupported"},
    ],
)
def test_rules_reject_invalid_internal_inputs_before_scoring(changes):
    result = strategy().evaluate(replace(features(), **changes))
    assert result.should_intervene is False
    assert result.score == 0.0
    assert result.reason_code == "insufficient_context"
    assert result.message == ""


@pytest.mark.parametrize(
    ("observed", "window", "planned", "openings", "expected"),
    [
        (299, 1200, 3600, 3, False),
        (300, 1200, 3600, 0, True),
        (300, 1500, 10000, None, True),
        (300, 1501, 10000, None, False),
        (300, 10000, 1500, 0, True),
        (300, 10000, 1501, 0, False),
        (300, 10000, 10000, 2, False),
        (300, 10000, 10000, 3, True),
        (0, 1200, 3600, 0, False),
    ],
)
def test_rules_decision_is_inclusive_at_each_threshold(
    observed, window, planned, openings, expected
):
    sample = replace(
        features(),
        observed_duration_seconds=observed,
        window_duration_seconds=window,
        planned_duration_seconds=planned,
        opening_count=openings,
    )
    first = strategy().evaluate(sample)
    assert first == strategy().evaluate(sample)
    assert first.should_intervene is expected
    assert first.reason_code == (
        "category_divergence" if expected else "category_mismatch_below_threshold"
    )
    assert bool(first.message) is expected
    assert first.explanation
    assert 0.0 <= first.score <= 1.0


@pytest.mark.parametrize(
    "changes",
    [
        {"should_intervene": "false"},
        {"should_intervene": 1},
        {"reason_code": ""},
        {"reason_code": "category_divergence"},
        {"explanation": ""},
        {"message": "intervention text for a negative decision"},
        {"strategy_name": "wrong-strategy"},
        {"strategy_version": "wrong-version"},
        {"should_intervene": True, "reason_code": "insufficient_context"},
        {"should_intervene": True, "reason_code": "category_divergence", "message": ""},
        {"score": float("nan")},
    ],
)
def test_safe_wrapper_rejects_invalid_results_instead_of_returning_them(changes, caplog):
    class MalformedStrategy(ReplacementStrategy):
        def evaluate(self, sample):
            result = super().evaluate(sample)
            # Simulate a faulty plugin returning an object without constructor validation.
            for name, value in changes.items():
                object.__setattr__(result, name, value)
            return result

    result = SafeDetectionStrategy(MalformedStrategy()).evaluate(features())
    assert result.should_intervene is False
    assert result.reason_code == "strategy_unavailable"
    assert result.score == 0.0
    assert result.message == ""
    assert result.strategy_name == "replacement"
    assert "detection_strategy_failed" in caplog.text
    assert "wrong-strategy" not in caplog.text
    assert "intervention text" not in caplog.text


@pytest.mark.parametrize("value", [None, object(), {"should_intervene": True}])
def test_safe_wrapper_rejects_non_result_objects(value):
    class InvalidObjectStrategy(ReplacementStrategy):
        def evaluate(self, _):
            return value

    result = SafeDetectionStrategy(InvalidObjectStrategy()).evaluate(features())
    assert result.should_intervene is False
    assert result.reason_code == "strategy_unavailable"
