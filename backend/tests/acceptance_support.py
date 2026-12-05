"""Synthetic BE-6 fixtures shared by SQLite and disposable PostgreSQL checks."""

import hashlib
from datetime import timedelta
from uuid import uuid4

from pydantic import SecretStr

from app.ml.acceptance import AcceptanceRow, SourceEntry, SourceRegistry
from app.ml.candidate import Pseudonymizer
from app.models import Intention, InterventionResponseEvent
from tests.dataset_support import CAPTURED, candidate_entities
from tests.test_ml_training import synthetic_samples

PSEUDO = Pseudonymizer(SecretStr("synthetic-be6-key-0123456789abcdef"))


def acceptance_entities():
    e = candidate_entities()
    e.metric.coverage_complete = True
    e.metric.divergence_detected = True
    e.metric.strategy_version = e.intervention.strategy_version = "rules-v1.1"
    e.metric.payload_fingerprint = hashlib.sha256(b"synthetic-be6-payload").hexdigest()
    e.intention = Intention(
        id=uuid4(),
        profile_id=e.profile.id,
        category=e.metric.declared_category,
        category_taxonomy_version=e.metric.category_taxonomy_version,
        starts_at=CAPTURED - timedelta(hours=1),
        ends_at=CAPTURED,
    )
    e.metric.intention_id = e.intention.id
    e.response = InterventionResponseEvent(
        id=uuid4(),
        client_response_id=uuid4(),
        profile_id=e.profile.id,
        intervention_id=e.intervention.id,
        action=e.intervention.status,
        responded_at=e.intervention.responded_at,
    )
    return e


def registry_for(e, origin="synthetic"):
    return SourceRegistry(
        version="eunora-source-registry-v1",
        entries=(
            SourceEntry(
                metric_id=e.metric.id,
                payload_fingerprint=e.metric.payload_fingerprint,
                origin=origin,
                review_reference="synthetic-fixture-review",
            ),
        ),
    )


def acceptance_rows(owners=12):
    return [
        AcceptanceRow(
            hashlib.sha256(sample.group_key.encode()).hexdigest(),
            hashlib.sha256(f"synthetic-evidence-{i}".encode()).hexdigest(),
            sample.sample.features,
            sample.sample.is_divergent,
        )
        for i, sample in enumerate(synthetic_samples(owners=owners))
    ]
