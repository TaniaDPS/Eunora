"""Stream a candidate into a private directory and publish the complete bundle.

An explicit output directory contains dataset.jsonl, manifest.json and private
provenance.private.json. A new
bundle is published with one atomic directory rename. Explicit replacement
temporarily moves the old complete bundle aside and restores it on failure;
there is never a directory containing only one newly published file.
"""

import hashlib
import json
import os
import shutil
import tempfile
from collections import Counter
from collections.abc import AsyncIterable
from dataclasses import dataclass, field
from datetime import UTC, datetime
from pathlib import Path
from uuid import uuid4

from app.domain.taxonomy import CURRENT_CATEGORY_TAXONOMY
from app.ml.candidate import CandidateDataError
from app.ml.dataset import DATASET_VERSION, FEATURE_VERSION
from app.ml.training import DEFAULT_TRAINING_CONFIG
from app.services.training_dataset import ExtractionResult


class CandidateQualityError(CandidateDataError):
    def __init__(self, manifest: dict[str, object]) -> None:
        super().__init__("Candidate does not meet minimum technical quality checks.")
        self.manifest = manifest


@dataclass(slots=True)
class QualitySummary:
    examined: int = 0
    included: int = 0
    exclusions: Counter[str] = field(default_factory=Counter)
    labels: Counter[int] = field(default_factory=Counter)
    # Only pseudonyms are retained; source rows are streamed and discarded.
    groups: set[str] = field(default_factory=set, repr=False)
    class_groups: dict[int, set[str]] = field(
        default_factory=lambda: {0: set(), 1: set()}, repr=False
    )
    declared: Counter[str] = field(default_factory=Counter)
    observed: Counter[str] = field(default_factory=Counter)
    contexts: Counter[str] = field(default_factory=Counter)

    def manifest(self, digest: str, generated_at: datetime) -> dict[str, object]:
        minimum_groups = DEFAULT_TRAINING_CONFIG.n_splits + 1
        checks = {
            "both_classes_present": self.labels[0] > 0 and self.labels[1] > 0,
            "sufficient_groups": len(self.groups) >= minimum_groups,
            "sufficient_groups_per_class": all(
                len(groups) >= minimum_groups for groups in self.class_groups.values()
            ),
            "valid_samples_only": True,
            "forbidden_fields_absent": True,
        }
        return {
            "dataset_version": DATASET_VERSION,
            "feature_version": FEATURE_VERSION,
            "category_taxonomy_version": CURRENT_CATEGORY_TAXONOMY.value,
            "generated_at": generated_at.astimezone(UTC).isoformat(),
            "examined_records": self.examined,
            "included_samples": self.included,
            "pseudonymous_groups": len(self.groups),
            "positive_labels": self.labels[1],
            "negative_labels": self.labels[0],
            "declared_category_distribution": dict(sorted(self.declared.items())),
            "observed_category_distribution": dict(sorted(self.observed.items())),
            "context_type_distribution": dict(sorted(self.contexts.items())),
            "exclusions": dict(sorted(self.exclusions.items())),
            "dataset_sha256": digest,
            "direct_identifiers_absent": True,
            "owner_grouping_applied": True,
            "representative_data_confirmed": False,
            "production_approved": False,
            "minimum_technical_checks": checks,
            "minimum_technical_checks_passed": all(checks.values()),
            "minimum_groups_per_class": minimum_groups,
            # Necessary counts do not prove that BE-S17 can find a valid split.
            "be_s17_partition_verified": False,
            "training_readiness_confirmed": False,
            "population_scope": "consented_labeled_intervention_candidates",
        }


def _restrict_permissions(path: Path, mode: int) -> None:
    try:
        path.chmod(mode)
    except OSError:
        # chmod is best effort on filesystems without POSIX permission support.
        pass


def _validate_destination(output: Path, overwrite: bool) -> None:
    if output.is_symlink() or not output.parent.is_dir():
        raise CandidateDataError("Output requires an existing parent and no symlink.")
    if not output.exists():
        return
    if not overwrite:
        raise CandidateDataError("Output already exists; explicit overwrite is required.")
    if (
        not output.is_dir()
        or {p.name for p in output.iterdir()}
        not in (
            {"dataset.jsonl", "manifest.json"},
            {"dataset.jsonl", "manifest.json", "provenance.private.json"},
        )
        or any(not p.is_file() or p.is_symlink() for p in output.iterdir())
    ):
        raise CandidateDataError("Only an existing candidate bundle can be replaced.")


async def export_candidate_bundle(
    results: AsyncIterable[ExtractionResult],
    output: Path,
    *,
    overwrite: bool = False,
    allow_incomplete: bool = False,
    generated_at: datetime | None = None,
) -> dict[str, object]:
    """No database writes, training or persistence outside the explicit destination.

    On quality failure the default policy returns a controlled report via
    CandidateQualityError and publishes nothing. allow_incomplete publishes a
    complete bundle whose manifest still reports failed technical checks.
    """
    generated_at = generated_at or datetime.now(UTC)
    if generated_at.tzinfo is None or generated_at.utcoffset() is None:
        raise CandidateDataError("Generation time must be timezone-aware.")
    output = output.absolute()
    _validate_destination(output, overwrite)
    temporary: Path | None = None
    backup: Path | None = None
    provenance: dict[str, str] = {}
    try:
        temporary = Path(tempfile.mkdtemp(prefix=".candidate-", dir=output.parent))
        _restrict_permissions(temporary, 0o700)
        summary = QualitySummary()
        digest = hashlib.sha256()
        dataset_path = temporary / "dataset.jsonl"
        with dataset_path.open("xb") as stream:
            _restrict_permissions(dataset_path, 0o600)
            async for result in results:
                summary.examined += 1
                if result.row is None:
                    if result.exclusion is None:
                        raise CandidateDataError("Extraction result has no row or exclusion.")
                    summary.exclusions[result.exclusion.value] += 1
                    continue
                if result.exclusion is not None:
                    raise CandidateDataError("Extraction result has both row and exclusion.")
                row = result.row.to_dict()
                if result.subject_digest is not None:
                    provenance[result.subject_digest] = result.row.group_key
                content = (
                    json.dumps(row, ensure_ascii=True, separators=(",", ":"), allow_nan=False)
                    + "\n"
                ).encode("utf-8")
                stream.write(content)
                digest.update(content)
                sample = result.row.sample
                summary.included += 1
                summary.labels[sample.is_divergent] += 1
                summary.groups.add(result.row.group_key)
                summary.class_groups[sample.is_divergent].add(result.row.group_key)
                summary.declared[sample.features.declared_category.value] += 1
                summary.observed[sample.features.observed_category.value] += 1
                summary.contexts[sample.features.context_type.value] += 1
            stream.flush()
            os.fsync(stream.fileno())
        manifest = summary.manifest(digest.hexdigest(), generated_at)
        provenance_path = temporary / "provenance.private.json"
        with provenance_path.open("x", encoding="utf-8") as private:
            _restrict_permissions(provenance_path, 0o600)
            json.dump({"version": 1, "subjects": provenance}, private, sort_keys=True)
            private.flush()
            os.fsync(private.fileno())
        if not allow_incomplete and not manifest["minimum_technical_checks_passed"]:
            raise CandidateQualityError(manifest)
        manifest_path = temporary / "manifest.json"
        with manifest_path.open("x", encoding="utf-8", newline="\n") as stream:
            _restrict_permissions(manifest_path, 0o600)
            json.dump(manifest, stream, ensure_ascii=True, indent=2, allow_nan=False)
            stream.write("\n")
            stream.flush()
            os.fsync(stream.fileno())
        # Reserve one stable destination for concurrent exporters; no-clobber is
        # enforced by an exclusive sibling lock, including explicit overwrites.
        lock_path = output.parent / f".{output.name}.export.lock"
        lock_fd = os.open(lock_path, os.O_CREAT | os.O_EXCL | os.O_WRONLY, 0o600)
        try:
            _validate_destination(output, overwrite)
            if output.exists():
                backup = output.parent / f".candidate-backup-{uuid4().hex}"
                os.replace(output, backup)
            os.replace(temporary, output)
            temporary = None
        except BaseException:
            if backup is not None:
                os.replace(backup, output)
                backup = None
            raise
        finally:
            os.close(lock_fd)
            lock_path.unlink()
        if backup is not None:
            shutil.rmtree(backup)
            backup = None
        return manifest
    except CandidateDataError:
        raise
    except Exception:
        raise CandidateDataError(
            "Candidate export failed; no partial bundle was published."
        ) from None
    finally:
        if temporary is not None:
            shutil.rmtree(temporary)
