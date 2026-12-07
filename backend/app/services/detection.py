import logging
import math
from dataclasses import dataclass
from datetime import datetime
from functools import lru_cache
from typing import Protocol, cast

from starlette.requests import Request

from app.core.config import settings
from app.domain.enums import DetectionContextType
from app.domain.taxonomy import CURRENT_CATEGORY_TAXONOMY, ActivityCategory, CategoryTaxonomyVersion
from app.ml import dataset
from app.ml.accumulated import RuleEvidence

logger = logging.getLogger(__name__)
# Request keeps FastAPI's special dependency injection; None preserves direct calls.
_NO_REQUEST = cast(Request, None)


@dataclass(frozen=True, slots=True)
class DetectionInput:
    declared_category: ActivityCategory | None
    observed_category: ActivityCategory
    window_duration_seconds: int
    observed_duration_seconds: int
    planned_duration_seconds: int | None
    opening_count: int | None
    context_type: DetectionContextType
    context_is_valid: bool
    category_taxonomy_version: CategoryTaxonomyVersion
    window_start: datetime | None = None
    time_zone: str | None = None

    def build_feature_record(self) -> dataset.FeatureRecord | dataset.ExcludedSample:
        if self.window_start is None or self.time_zone is None:
            return dataset.ExcludedSample(dataset.ExclusionReason.INVALID_CONTEXT)
        return dataset.build_features(
            dataset.FeatureInput(
                declared_category=self.declared_category,
                observed_category=self.observed_category,
                context_type=self.context_type,
                context_is_valid=self.context_is_valid,
                category_taxonomy_version=self.category_taxonomy_version,
                window_duration_seconds=self.window_duration_seconds,
                observed_duration_seconds=self.observed_duration_seconds,
                planned_duration_seconds=self.planned_duration_seconds,
                opening_count=self.opening_count,
                window_start=self.window_start,
                time_zone=self.time_zone,
            )
        )


@dataclass(frozen=True, slots=True)
class DetectionResult:
    should_intervene: bool
    # Rules: normalized signal intensity. Random Forest: estimated divergence probability.
    # Interpret the score using strategy_name and strategy_version.
    # Only should_intervene determines the intervention decision.
    score: float
    reason_code: str
    message: str
    explanation: str
    strategy_name: str
    strategy_version: str
    evidence: RuleEvidence | None = None

    def __post_init__(self) -> None:
        if (
            not isinstance(self.score, float)
            or not math.isfinite(self.score)
            or not 0.0 <= self.score <= 1.0
        ):
            raise ValueError("score must be a finite float between 0.0 and 1.0")
        if not isinstance(self.should_intervene, bool):
            raise ValueError("should_intervene must be a boolean")
        for value, maximum in (
            (self.strategy_name, 50),
            (self.strategy_version, 50),
            (self.reason_code, 80),
            (self.explanation, 500),
        ):
            if not isinstance(value, str) or not value.strip() or len(value) > maximum:
                raise ValueError("Invalid detection result metadata")
        if not isinstance(self.message, str) or len(self.message) > 280:
            raise ValueError("Invalid detection result message")
        if self.should_intervene != bool(self.message.strip()):
            raise ValueError("Detection message contradicts the decision")
        negative_reasons = {
            "insufficient_context",
            "aligned_category",
            "category_mismatch_below_threshold",
            "divergence_below_threshold",
            "strategy_unavailable",
        }
        if (self.should_intervene and self.reason_code in negative_reasons) or (
            not self.should_intervene and self.reason_code == "category_divergence"
        ):
            raise ValueError("Detection reason contradicts the decision")


class DetectionStrategy(Protocol):
    name: str
    version: str

    def evaluate(self, features: DetectionInput) -> DetectionResult: ...


class RuleBasedDetectionStrategy:
    """Provisional intention-behaviour rules; this is not an AI model."""

    def __init__(
        self,
        *,
        name: str,
        version: str,
        minimum_off_task_seconds: int,
        window_share_threshold: float,
        planned_share_threshold: float,
        minimum_openings: int,
    ) -> None:
        self.name = name
        self.version = version
        self.minimum_off_task_seconds = minimum_off_task_seconds
        self.window_share_threshold = window_share_threshold
        self.planned_share_threshold = planned_share_threshold
        self.minimum_openings = minimum_openings

    def evaluate(self, features: DetectionInput) -> DetectionResult:
        if not self._has_sufficient_context(features):
            return self._result(False, 0.0, "insufficient_context")

        if features.declared_category == features.observed_category:
            return self._result(False, 0.0, "aligned_category")

        window_share = features.observed_duration_seconds / features.window_duration_seconds
        planned_seconds = features.planned_duration_seconds or 1
        planned_share = features.observed_duration_seconds / planned_seconds
        opening_share = (features.opening_count or 0) / self.minimum_openings
        raw_score = max(window_share, planned_share, opening_share)
        score = round(min(max(raw_score, 0.0), 1.0), 4)

        enough_duration = features.observed_duration_seconds >= self.minimum_off_task_seconds
        enough_share = (
            window_share >= self.window_share_threshold
            or planned_share >= self.planned_share_threshold
        )
        enough_openings = (features.opening_count or 0) >= self.minimum_openings
        should_intervene = enough_duration and (enough_share or enough_openings)
        reason = "category_divergence" if should_intervene else "category_mismatch_below_threshold"
        return self._result(should_intervene, score, reason)

    @staticmethod
    def _has_sufficient_context(features: DetectionInput) -> bool:
        # Rules need no time-zone features, but must reject invalid evidence just
        # as BE-S16 does before computing ratios or making a decision.
        counts = (
            features.window_duration_seconds,
            features.observed_duration_seconds,
            features.planned_duration_seconds,
            features.opening_count if features.opening_count is not None else 0,
        )
        try:
            if not all(
                isinstance(value, int)
                and not isinstance(value, bool)
                and value >= 0
                and math.isfinite(value)
                for value in counts
            ):
                return False
        except OverflowError:
            return False
        return (
            features.context_is_valid is True
            and isinstance(features.context_type, DetectionContextType)
            and features.context_type
            in {DetectionContextType.INTENTION, DetectionContextType.FOCUS_SESSION}
            and features.category_taxonomy_version == CURRENT_CATEGORY_TAXONOMY
            and isinstance(features.declared_category, ActivityCategory)
            and features.declared_category != ActivityCategory.UNKNOWN
            and isinstance(features.observed_category, ActivityCategory)
            and features.observed_category != ActivityCategory.UNKNOWN
            and features.window_duration_seconds > 0
            and features.observed_duration_seconds <= features.window_duration_seconds
            and features.planned_duration_seconds is not None
            and features.planned_duration_seconds > 0
        )

    def _result(self, should_intervene: bool, score: float, reason: str) -> DetectionResult:
        if should_intervene:
            message = "¿Quieres volver a tu actividad o continuar de forma intencional?"
            explanation = (
                "La categoría agregada observada difiere de la actividad declarada y superó "
                "los umbrales provisionales. No se analizaron aplicaciones ni contenido privado."
            )
        else:
            message = ""
            explanation = "No hay contexto suficiente o evidencia para intervenir."
        return DetectionResult(
            should_intervene=should_intervene,
            score=score,
            reason_code=reason,
            message=message,
            explanation=explanation,
            strategy_name=self.name,
            strategy_version=self.version,
        )


class SafeDetectionStrategy:
    """Turns detector failures into an explicit non-intervention decision."""

    def __init__(self, inner: DetectionStrategy) -> None:
        self.inner = inner
        self.name = inner.name
        self.version = inner.version

    def evaluate(self, features: DetectionInput) -> DetectionResult:
        try:
            result = self.inner.evaluate(features)
            if not isinstance(result, DetectionResult):
                raise ValueError("Strategy did not return a DetectionResult")
            # Revalidate even objects returned without dataclass construction.
            DetectionResult.__post_init__(result)
            if result.strategy_name != self.name or result.strategy_version != self.version:
                raise ValueError("Strategy result does not match its configured identity")
            return result
        except Exception:
            # Exception text/tracebacks may contain model inputs or filesystem paths.
            logger.error(
                "detection_strategy_failed strategy=%s version=%s", self.name, self.version
            )
            return DetectionResult(
                should_intervene=False,
                score=0.0,
                reason_code="strategy_unavailable",
                message="",
                explanation="No intervention was generated because the strategy was unavailable.",
                strategy_name=self.name,
                strategy_version=self.version,
            )


@lru_cache(maxsize=1)
def _cached_detection_strategy() -> DetectionStrategy:
    """Initialized by FastAPI lifespan; reuse the same strategy for every request."""
    if settings.detection_backend == "random_forest":
        from app.ml.artifact import load_model_artifact
        from app.services.random_forest import RandomForestDetectionStrategy

        return SafeDetectionStrategy(RandomForestDetectionStrategy(load_model_artifact(settings)))
    return SafeDetectionStrategy(
        RuleBasedDetectionStrategy(
            name=settings.detection_strategy_name,
            version=settings.detection_strategy_version,
            minimum_off_task_seconds=settings.detection_min_off_task_seconds,
            window_share_threshold=settings.detection_window_share_threshold,
            planned_share_threshold=settings.detection_planned_share_threshold,
            minimum_openings=settings.detection_min_openings,
        )
    )


class _DetectionStrategyProvider:
    def __call__(self, request: Request = _NO_REQUEST) -> DetectionStrategy:
        # A running application owns its strategy, even while another application
        # starts with different settings in this process. No HTTP configuration.
        if request is not None:
            strategy = getattr(request.app.state, "detection_strategy", None)
            if strategy is not None:
                return cast(DetectionStrategy, strategy)
        # Preserve direct service/test calls and ASGI clients without a lifespan.
        return _cached_detection_strategy()

    def cache_clear(self) -> None:
        _cached_detection_strategy.cache_clear()


get_detection_strategy = _DetectionStrategyProvider()
