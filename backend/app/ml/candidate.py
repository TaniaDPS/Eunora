"""Internal BE-S19 candidate rows. Never contains raw owner or human signals."""

import hashlib
import hmac
import re
from dataclasses import dataclass, field
from uuid import UUID

from pydantic import SecretStr

from app.domain.taxonomy import CURRENT_CATEGORY_TAXONOMY
from app.ml.dataset import (
    DATASET_NAME,
    DATASET_VERSION,
    FEATURE_NAMES,
    FEATURE_VERSION,
    TARGET_NAME,
    DatasetMetadata,
    ExcludedSample,
    FeatureValue,
    TrainingSample,
    validate_feature_snapshot,
)

CANDIDATE_FIELDS = (
    "group_key",
    *FEATURE_NAMES,
    TARGET_NAME,
    "dataset_version",
    "feature_version",
    "category_taxonomy_version",
)


class CandidateDataError(ValueError):
    """Controlled failure containing no row, identifier, path or secret."""


@dataclass(frozen=True, slots=True)
class Pseudonymizer:
    secret: SecretStr = field(repr=False)

    def __post_init__(self) -> None:
        if (
            not isinstance(self.secret, SecretStr)
            or len(self.secret.get_secret_value().encode("utf-8")) < 32
        ):
            raise CandidateDataError("HMAC secret must contain at least 32 bytes.")

    def group_key(self, profile_id: UUID) -> str:
        message = f"{DATASET_NAME}\0{DATASET_VERSION}\0{profile_id}".encode()
        return hmac.new(
            self.secret.get_secret_value().encode("utf-8"), message, hashlib.sha256
        ).hexdigest()

    def evidence_key(self, metric_id: UUID) -> str:
        message = f"eunora-acceptance-evidence-v1\0{metric_id}".encode()
        return hmac.new(
            self.secret.get_secret_value().encode("utf-8"), message, hashlib.sha256
        ).hexdigest()


@dataclass(frozen=True, slots=True)
class CandidateRow:
    group_key: str = field(repr=False)
    sample: TrainingSample = field(repr=False)

    def to_dict(self) -> dict[str, FeatureValue]:
        sample = self.sample
        if (
            not isinstance(self.group_key, str)
            or re.fullmatch(r"[0-9a-f]{64}", self.group_key) is None
            or not isinstance(sample, TrainingSample)
            or sample.metadata != DatasetMetadata()
            or type(sample.is_divergent) is not int
            or sample.is_divergent not in (0, 1)
        ):
            raise CandidateDataError("Invalid candidate row.")
        try:
            features = validate_feature_snapshot(sample.features.to_dict())
        except (AttributeError, TypeError, ValueError, OverflowError):
            raise CandidateDataError("Invalid candidate features.") from None
        if isinstance(features, ExcludedSample):
            raise CandidateDataError("Invalid candidate features.")
        return {
            "group_key": self.group_key,
            **features.to_dict(),
            TARGET_NAME: sample.is_divergent,
            "dataset_version": DATASET_VERSION,
            "feature_version": FEATURE_VERSION,
            "category_taxonomy_version": CURRENT_CATEGORY_TAXONOMY.value,
        }
