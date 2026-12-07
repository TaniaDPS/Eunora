"""Offline acceptance contract. Never a divergence predictor or runtime release."""

import re
from dataclasses import dataclass, field
from datetime import UTC, datetime
from typing import Final, Literal
from uuid import UUID

from pydantic import BaseModel, ConfigDict, Field

from app.core.errors import ConflictError
from app.domain.enums import InterventionStatus
from app.domain.taxonomy import CURRENT_CATEGORY_TAXONOMY
from app.ml import accumulated
from app.ml.candidate import CandidateDataError
from app.ml.dataset import (
    FEATURE_VERSION,
    BinaryLabel,
    ExcludedSample,
    FeatureRecord,
    FeatureValue,
    validate_feature_snapshot,
)
from app.models import Intervention, InterventionResponseEvent
from app.services.intervention_state import validate_intervention_transition

DATASET_NAME: Final = "eunora-intervention-acceptance"
DATASET_VERSION: Final = "eunora-acceptance-dataset-v1"
TARGET_NAME: Final = "intervention_accepted"
TARGET_VERSION: Final = "eunora-acceptance-target-v1"
EVIDENCE_VERSION: Final = "individual-metric-v1"
ARTIFACT_VERSION: Final = "eunora-acceptance-rf-artifact-v1"
type DataOrigin = Literal["verified_real", "synthetic"]


def utc(at: datetime) -> datetime:
    # SQLite fixtures lose timezone information; production columns are timestamptz.
    return at.replace(tzinfo=UTC) if at.tzinfo is None else at.astimezone(UTC)


def acceptance_label(
    intervention: Intervention,
    responses: list[InterventionResponseEvent],
    *,
    as_of: datetime,
) -> BinaryLabel | None:
    """Replay all human responses through the operational transition validator.

    Utility/false-positive feedback deliberately does not enter this function.
    Missing history, conflicting final states and equal timestamps fail closed.
    """
    status = InterventionStatus.PENDING
    postponed_until = None
    previous_at = utc(intervention.generated_at)
    if previous_at > utc(as_of) or not responses:
        return None
    for response in sorted(responses, key=lambda item: utc(item.responded_at)):
        at = utc(response.responded_at)
        until = utc(response.postponed_until) if response.postponed_until else None
        if (
            response.profile_id != intervention.profile_id
            or response.intervention_id != intervention.id
            or at <= previous_at
            or at > utc(as_of)
            or not isinstance(response.action, InterventionStatus)
        ):
            return None
        try:
            validate_intervention_transition(
                current_status=status,
                current_postponed_until=postponed_until,
                next_status=response.action,
                next_postponed_until=until,
                now=at,
            )
        except ConflictError:
            return None
        status, postponed_until, previous_at = response.action, until, at
    if (
        status != intervention.status
        or intervention.responded_at is None
        or utc(intervention.responded_at) != previous_at
        or (utc(intervention.postponed_until) if intervention.postponed_until else None)
        != postponed_until
    ):
        return None
    if status == InterventionStatus.ACCEPTED:
        return 1
    if status in (InterventionStatus.REJECTED, InterventionStatus.INTENTIONAL_USE):
        return 0
    return None


class SourceEntry(BaseModel):
    model_config = ConfigDict(extra="forbid", frozen=True, hide_input_in_errors=True)
    metric_id: UUID = Field(repr=False)
    payload_fingerprint: str = Field(pattern=r"^[a-f0-9]{64}$", repr=False)
    origin: DataOrigin
    review_reference: str = Field(pattern=r"^[A-Za-z0-9._-]{1,80}$", repr=False)


class SourceRegistry(BaseModel):
    """Restricted, externally reviewed allowlist; the DB has no origin column.

    A matching UUID alone is insufficient: bind the review to the captured payload.
    This is an operator attestation, not an automated proof of real-world origin.
    """

    model_config = ConfigDict(extra="forbid", frozen=True, hide_input_in_errors=True)
    version: Literal["eunora-source-registry-v1"]
    entries: tuple[SourceEntry, ...] = Field(repr=False)

    def index(self) -> dict[UUID, SourceEntry]:
        indexed = {entry.metric_id: entry for entry in self.entries}
        if len(indexed) != len(self.entries):
            raise CandidateDataError("Duplicate source registry entry.")
        return indexed


@dataclass(frozen=True, slots=True)
class AcceptanceRow:
    group_key: str = field(repr=False)
    evidence_key: str = field(repr=False)
    features: FeatureRecord = field(repr=False)
    intervention_accepted: BinaryLabel

    def to_dict(self) -> dict[str, FeatureValue]:
        if (
            any(
                not isinstance(key, str) or re.fullmatch(r"[0-9a-f]{64}", key) is None
                for key in (self.group_key, self.evidence_key)
            )
            or type(self.intervention_accepted) is not int
            or self.intervention_accepted not in (0, 1)
            or not isinstance(self.features, FeatureRecord)
            or isinstance(validate_feature_snapshot(self.features.to_dict()), ExcludedSample)
        ):
            raise CandidateDataError("Invalid acceptance row.")
        return {
            "group_key": self.group_key,
            "evidence_key": self.evidence_key,
            **self.features.to_dict(),
            TARGET_NAME: self.intervention_accepted,
            "dataset_version": DATASET_VERSION,
            "target_version": TARGET_VERSION,
            "evidence_version": EVIDENCE_VERSION,
            "feature_version": FEATURE_VERSION,
            "category_taxonomy_version": CURRENT_CATEGORY_TAXONOMY.value,
        }


@dataclass(frozen=True, slots=True)
class AccumulatedAcceptanceRow:
    group_key: str = field(repr=False)
    evidence_key: str = field(repr=False)
    features: dict[str, FeatureValue] = field(repr=False)
    intervention_accepted: BinaryLabel

    def to_dict(self) -> dict[str, FeatureValue]:
        if (
            any(
                not isinstance(key, str) or re.fullmatch(r"[0-9a-f]{64}", key) is None
                for key in (self.group_key, self.evidence_key)
            )
            or type(self.intervention_accepted) is not int
            or self.intervention_accepted not in (0, 1)
        ):
            raise CandidateDataError("Invalid accumulated acceptance row.")
        accumulated.feature_values(self.features)
        return {
            "group_key": self.group_key,
            "evidence_key": self.evidence_key,
            **self.features,
            TARGET_NAME: self.intervention_accepted,
            "dataset_version": accumulated.DATASET_VERSION,
            "target_version": TARGET_VERSION,
            "evidence_version": accumulated.EVIDENCE_VERSION,
            "feature_version": accumulated.FEATURE_VERSION,
            "category_taxonomy_version": CURRENT_CATEGORY_TAXONOMY.value,
        }


type AcceptanceSample = AcceptanceRow | AccumulatedAcceptanceRow
