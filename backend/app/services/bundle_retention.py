"""Only explicitly managed candidate directories; no model/backup glob deletion."""

import hashlib
import json
import shutil
from datetime import UTC, datetime, timedelta
from pathlib import Path


def purge_managed_backups(root: Path, *, now: datetime) -> int:
    """Only sidecar-enrolled dumps in an explicitly marked directory."""
    root = root.resolve(strict=True)
    if not root.is_dir() or not (root / ".eunora-private-backups").is_file():
        raise ValueError("An explicitly marked private backup root is required")
    removed = 0
    for sidecar in root.glob("*.backup.json"):
        if sidecar.is_symlink() or not sidecar.is_file():
            continue
        metadata = json.loads(sidecar.read_text(encoding="utf-8"))
        name = metadata["file"]
        if not isinstance(name, str) or Path(name).name != name or name in {".", ".."}:
            raise ValueError("Backup escaped the managed root")
        dump = root / name
        if dump.is_symlink() or not dump.is_file() or dump.resolve().parent != root:
            raise ValueError("Backup must be a regular file inside its managed root")
        at = datetime.fromisoformat(metadata["generated_at"])
        if at.tzinfo is None:
            raise ValueError("Backup timestamp must be aware")
        if at >= now - timedelta(days=30):
            continue
        with dump.open("rb") as stream:
            digest = hashlib.file_digest(stream, "sha256").hexdigest()
        if digest != metadata["sha256"]:
            raise ValueError("Backup changed after enrollment")
        dump.unlink()
        sidecar.unlink()
        removed += 1
    return removed


def purge_candidate_bundles(root: Path, restricted: set[str], *, now: datetime) -> int:
    root = root.resolve(strict=True)
    if not root.is_dir() or not (root / ".eunora-private-bundles").is_file():
        raise ValueError("An explicitly marked private bundle root is required")
    removed = 0
    for path in root.iterdir():
        if path.is_symlink() or not path.is_dir():
            continue
        resolved = path.resolve(strict=True)
        if resolved.parent != root:
            raise ValueError("Bundle escaped the managed root")
        manifest = path / "manifest.json"
        dataset = path / "dataset.jsonl"
        if (
            not manifest.is_file()
            or not dataset.is_file()
            or manifest.is_symlink()
            or dataset.is_symlink()
        ):
            continue
        metadata = json.loads(manifest.read_text(encoding="utf-8"))
        at = datetime.fromisoformat(metadata["generated_at"])
        if at.tzinfo is None:
            at = at.replace(tzinfo=UTC)
        private = path / "provenance.private.json"
        if private.is_symlink():
            raise ValueError("Private provenance cannot be a symlink")
        provenance = json.loads(private.read_text(encoding="utf-8")) if private.is_file() else None
        # Missing provenance cannot prove exclusion after a withdrawal: retire it.
        affected = bool(restricted) and (
            not provenance
            or not provenance.get("subjects")
            or bool(restricted.intersection(provenance["subjects"]))
        )
        if at < now - timedelta(days=30) or affected:
            shutil.rmtree(resolved)
            removed += 1
    return removed
