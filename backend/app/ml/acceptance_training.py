"""Acceptance evaluation reusing BE-S17 pipelines, splits and fitting mechanics."""

import hashlib
import json
from collections import Counter
from collections.abc import Sequence
from dataclasses import asdict, dataclass, field
from statistics import fmean, pstdev
from typing import Any
from warnings import catch_warnings, simplefilter

from sklearn.exceptions import ConvergenceWarning  # type: ignore[import-untyped]
from sklearn.metrics import average_precision_score  # type: ignore[import-untyped]
from sklearn.pipeline import Pipeline  # type: ignore[import-untyped]

from app.ml import accumulated
from app.ml.acceptance import AcceptanceSample, AccumulatedAcceptanceRow
from app.ml.dataset import FEATURE_NAMES
from app.ml.training import (
    DEFAULT_TRAINING_CONFIG,
    GroupFold,
    ModelName,
    SplitPlan,
    TrainingConfig,
    TrainingDataError,
    TrainingMatrix,
    _interpret,
    _metrics,
    _split_groups,
    build_model_pipeline,
    fit_predict_probabilities,
)


@dataclass(frozen=True, slots=True)
class AcceptanceTrainingResult:
    report: dict[str, Any]
    pipeline: Pipeline = field(repr=False, compare=False)


def _partition_summary(
    matrix: TrainingMatrix, groups: tuple[int, ...], indices: tuple[int, ...]
) -> dict[str, Any]:
    return {
        "samples": len(indices),
        "owners": len({groups[index] for index in indices}),
        "class_distribution": dict(
            sorted(Counter(matrix.labels[index] for index in indices).items())
        ),
        "owners_per_class": {
            str(label): len({groups[i] for i in indices if matrix.labels[i] == label})
            for label in (0, 1)
        },
    }


def prepare_acceptance(
    rows: Sequence[AcceptanceSample], config: TrainingConfig = DEFAULT_TRAINING_CONFIG
) -> tuple[TrainingMatrix, tuple[int, ...], SplitPlan]:
    if not rows:
        raise TrainingDataError("Training requires nonempty eligible samples.")
    seen: set[str] = set()
    codes: dict[str, int] = {}
    features = (
        accumulated.FEATURE_NAMES
        if isinstance(rows[0], AccumulatedAcceptanceRow)
        else FEATURE_NAMES
    )
    values = []
    for row in rows:
        if type(row) is not type(rows[0]):
            raise TrainingDataError("Acceptance feature contracts cannot be mixed.")
        record = row.to_dict()
        values.append(tuple(record[name] for name in features))
        if row.evidence_key in seen:
            raise TrainingDataError("Duplicate evidence in acceptance dataset.")
        seen.add(row.evidence_key)
    matrix = TrainingMatrix(
        features,
        tuple(values),
        tuple(row.intervention_accepted for row in rows),
    )
    if set(matrix.labels) != {0, 1}:
        raise TrainingDataError("Training requires both acceptance classes.")
    groups = tuple(codes.setdefault(row.group_key, len(codes)) for row in rows)
    plan = _split_groups(matrix, groups, config)
    return matrix, groups, plan


def train_acceptance(
    rows: Sequence[AcceptanceSample], config: TrainingConfig = DEFAULT_TRAINING_CONFIG
) -> AcceptanceTrainingResult:
    """Technical evaluation only; authorization is enforced by the bundle loader.

    This in-memory entry point is also used by synthetic tests. It grants no
    permission to publish or activate a fitted estimator.
    """
    matrix, groups, plan = prepare_acceptance(rows, config)
    accumulated_features = matrix.feature_names == accumulated.FEATURE_NAMES
    evaluations: dict[str, Any] = {}
    official = None
    try:
        for model in ("majority_class", "logistic_regression", "random_forest"):
            name: ModelName = model
            fold_reports = []
            for fold in (*plan.folds, GroupFold(plan.train_indices, plan.holdout_indices)):
                pipeline = build_model_pipeline(
                    name, config, accumulated_features=accumulated_features
                )
                with catch_warnings():
                    simplefilter("error", ConvergenceWarning)
                    probabilities = fit_predict_probabilities(
                        pipeline, matrix, fold.train_indices, fold.validation_indices
                    )
                labels = [matrix.labels[i] for i in fold.validation_indices]
                metrics, confusion = _metrics(labels, probabilities, config.threshold)
                values = asdict(metrics)
                # Precision is undefined when no positives are predicted. F1=0
                # remains defined with actual positives in every validated fold.
                if not any(p >= config.threshold for p in probabilities):
                    values["precision"] = None
                values["average_precision"] = float(average_precision_score(labels, probabilities))
                fold_reports.append(
                    {
                        "metrics": values,
                        "confusion_matrix": asdict(confusion),
                        "training": _partition_summary(matrix, groups, fold.train_indices),
                        "validation": _partition_summary(matrix, groups, fold.validation_indices),
                    }
                )
            cv = fold_reports[:-1]
            metric_names = tuple(fold_reports[0]["metrics"])
            mean, std = {}, {}
            for metric_name in metric_names:
                column = [item["metrics"][metric_name] for item in cv]
                # Do not quietly drop undefined folds from the aggregate.
                mean[metric_name] = None if None in column else fmean(column)
                std[metric_name] = None if None in column else pstdev(column)
            evaluations[model] = {
                "cross_validation": {"folds": cv, "mean": mean, "std": std},
                "holdout": fold_reports[-1],
                "parameters": pipeline.named_steps["classifier"].get_params(),
                "interpretation": []
                if name == "majority_class"
                else [
                    asdict(item)
                    for item in _interpret(
                        pipeline, name, accumulated_features=accumulated_features
                    )
                ],
            }
            if name == "random_forest":
                official = pipeline
    except (ConvergenceWarning, ValueError, TypeError, OverflowError, FloatingPointError):
        raise TrainingDataError("Acceptance models could not be fitted or evaluated.") from None
    assert official is not None
    # Positions, not owner keys, support auditing identical splits across models.
    plan_data = asdict(plan)
    plan_sha256 = hashlib.sha256(json.dumps(plan_data, sort_keys=True).encode()).hexdigest()
    return AcceptanceTrainingResult(
        {
            "config": asdict(config),
            "official_candidate": "random_forest",
            "models": evaluations,
            "partitions": plan_data,
            "partition_sha256": plan_sha256,
            "total": _partition_summary(matrix, groups, tuple(range(len(rows)))),
            "average_precision_definition": (
                "Non-interpolated sum of precision weighted by recall increments "
                "(sklearn.average_precision_score); not trapezoidal PR-AUC."
            ),
            "warnings": [
                "Technical feasibility does not establish scientific quality "
                "or promotion readiness.",
                "Conditional on rule-eligible interventions with conclusive responses; "
                "response selection bias applies.",
                "No causal estimate of intervention need, utility or effectiveness.",
                "Owner-disjoint evaluation does not enforce temporal ordering: "
                "minimized rows omit capture timestamps. "
                "Assess future performance using prospectively recorded shadow predictions.",
                "Random Forest is the fixed candidate; superiority is not assumed.",
            ],
            "production_approved": False,
            "operational_activation_allowed": False,
        },
        official,
    )
