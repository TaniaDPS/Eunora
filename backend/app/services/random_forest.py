"""Inference only: no training, file access or network operations per metric."""

from math import isfinite
from numbers import Real

from app.ml import dataset
from app.ml.artifact import ModelArtifact, positive_class_index
from app.services.detection import DetectionInput, DetectionResult


class RandomForestDetectionStrategy:
    name = "random_forest"

    def __init__(self, artifact: ModelArtifact) -> None:
        self.artifact = artifact
        self.version = artifact.model_version

    def evaluate(self, features: DetectionInput) -> DetectionResult:
        record = features.build_feature_record()
        if isinstance(record, dataset.ExcludedSample):
            return self._result(False, 0.0, "insufficient_context")
        values = record.to_dict()
        row = tuple(values[name] for name in self.artifact.feature_names)
        pipeline = self.artifact.pipeline
        positive_index = positive_class_index(pipeline, self.artifact.positive_class)
        probabilities = pipeline.predict_proba([row])
        if getattr(probabilities, "shape", None) != (1, 2):
            raise ValueError("Invalid model probability dimensions")
        for probability in probabilities[0]:
            if (
                not isinstance(probability, Real)
                or isinstance(probability, bool)
                or not isfinite(float(probability))
                or not 0.0 <= float(probability) <= 1.0
            ):
                raise ValueError("Invalid model probability")
        if not isfinite(float(sum(probabilities[0]))) or abs(sum(probabilities[0]) - 1.0) > 1e-6:
            raise ValueError("Invalid model probability sum")
        score = float(probabilities[0][positive_index])
        decision = score >= self.artifact.threshold
        return self._result(
            decision, score, "category_divergence" if decision else "divergence_below_threshold"
        )

    def _result(self, decision: bool, score: float, reason: str) -> DetectionResult:
        return DetectionResult(
            should_intervene=decision,
            score=score,
            reason_code=reason,
            message="¿Quieres volver a tu actividad o continuar de forma intencional?"
            if decision
            else "",
            explanation=(
                "La probabilidad estimada de divergencia alcanzó el umbral del modelo. "
                "Se usaron categorías y métricas agregadas, sin analizar contenido privado."
                if decision
                else "No hay contexto suficiente o evidencia para intervenir."
            ),
            strategy_name=self.name,
            strategy_version=self.version,
        )
