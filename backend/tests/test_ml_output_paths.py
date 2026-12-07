"""Source-layout and destination security checks; no database or real data."""

from argparse import Namespace
from pathlib import Path
from unittest.mock import Mock

import pytest

from app.ml import offline, paths
from app.ml.acceptance import SourceRegistry
from app.ml.candidate import CandidateDataError
from scripts import export_training_dataset as exporter


def source_tree(base: Path, *, monorepo: bool = False) -> tuple[Path, Path]:
    root = base / "source"
    application = root / "backend" if monorepo else root
    module = application / "app" / "ml" / "paths.py"
    module.parent.mkdir(parents=True)
    module.touch()
    (application / "pyproject.toml").write_text(
        '[project]\nname = "bienestar-digital-api"\n', encoding="utf-8"
    )
    if monorepo:
        (root / "frontend").mkdir()
    return root, module


@pytest.mark.parametrize("layout", ["docker", "monorepo", "archive", "worktree"])
def test_protected_root_and_external_temporary_destination(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, layout: str
) -> None:
    root, module = source_tree(tmp_path, monorepo=layout != "docker")
    if layout == "monorepo":
        (root / ".git").mkdir()
    elif layout == "worktree":
        (root / ".git").write_text("gitdir: elsewhere", encoding="utf-8")
    monkeypatch.setattr(paths, "__file__", str(module))
    # Discovery must also work from an unrelated working directory.
    monkeypatch.chdir(tmp_path)
    assert paths.protected_root() == root.resolve()
    assert paths.external_output(Path("candidate")) == tmp_path.resolve() / "candidate"
    assert not (tmp_path / "candidate").exists()
    application = module.parent.parent.parent
    monkeypatch.chdir(application)
    relative = Path("..") / "candidate"
    if layout != "docker":
        relative = Path("..") / relative
    assert paths.external_output(relative) == tmp_path.resolve() / "candidate"


def test_git_root_protects_other_repository_directories(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    root, module = source_tree(tmp_path / "repository")
    repository = root.parent
    (repository / ".git").mkdir()
    monkeypatch.setattr(paths, "__file__", str(module))
    assert paths.protected_root() == repository.resolve()
    with pytest.raises(CandidateDataError, match="outside"):
        paths.external_output(repository / "candidate")


@pytest.mark.parametrize("case", ["missing", "malformed", "wrong_project", "wrong_layout"])
def test_unknown_root_fails_closed(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, case: str
) -> None:
    root, module = source_tree(tmp_path)
    metadata = root / "pyproject.toml"
    if case == "missing":
        metadata.unlink()
    elif case == "malformed":
        metadata.write_text("[broken", encoding="utf-8")
    elif case == "wrong_project":
        metadata.write_text('[project]\nname = "other"\n', encoding="utf-8")
    else:
        module = root / "paths.py"
        module.touch()
    monkeypatch.setattr(paths, "__file__", str(module))
    with pytest.raises(CandidateDataError, match="protected application root"):
        paths.external_output(tmp_path / "candidate")
    assert not (tmp_path / "candidate").exists()


@pytest.mark.parametrize(
    "case",
    [
        "root",
        "backend",
        "frontend",
        "relative",
        "dotdot",
        "missing",
        "missing_dotdot",
        "file_parent",
    ],
)
def test_unsafe_destinations_are_rejected_before_loading_or_training(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, case: str
) -> None:
    root, module = source_tree(tmp_path, monorepo=True)
    monkeypatch.setattr(paths, "__file__", str(module))
    monkeypatch.chdir(tmp_path)
    output = root
    if case in ("backend", "frontend"):
        output = root / case / "candidate"
    elif case == "relative":
        output = Path("source") / "candidate"
    elif case == "dotdot":
        outside = tmp_path / "outside"
        outside.mkdir()
        output = outside / ".." / "source" / "candidate"
    elif case == "missing":
        output = tmp_path / "missing" / "candidate"
    elif case == "missing_dotdot":
        output = tmp_path / "missing" / ".." / "candidate"
    elif case == "file_parent":
        parent = tmp_path / "file"
        parent.touch()
        output = parent / "candidate"
    loader = Mock()
    trainer = Mock()
    monkeypatch.setattr(offline, "load_acceptance_bundle", loader)
    monkeypatch.setattr(offline, "train_acceptance", trainer)
    with pytest.raises(CandidateDataError, match="outside"):
        offline.train_bundle(
            tmp_path / "bundle",
            output,
            manifest_sha256="a" * 64,
            privacy_review=tmp_path / "review.json",
            privacy_review_sha256="b" * 64,
            data_origin="synthetic",
        )
    loader.assert_not_called()
    trainer.assert_not_called()


@pytest.mark.parametrize("kind", ["directory", "file"])
def test_training_never_overwrites_existing_destinations(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, kind: str
) -> None:
    output = tmp_path / "existing"
    if kind == "directory":
        output.mkdir()
        sentinel = output / "keep"
    else:
        sentinel = output
    sentinel.write_bytes(b"keep")
    loader = Mock()
    monkeypatch.setattr(offline, "load_acceptance_bundle", loader)
    with pytest.raises(CandidateDataError, match="new private directory"):
        offline.train_bundle(
            tmp_path / "bundle",
            output,
            manifest_sha256="a" * 64,
            privacy_review=tmp_path / "review.json",
            privacy_review_sha256="b" * 64,
            data_origin="synthetic",
        )
    loader.assert_not_called()
    assert sentinel.read_bytes() == b"keep"


@pytest.mark.parametrize("case", ["destination", "dangling", "parent", "escape", "loop"])
def test_symlink_destinations_and_ancestors_are_rejected(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, case: str
) -> None:
    root, module = source_tree(tmp_path, monorepo=True)
    monkeypatch.setattr(paths, "__file__", str(module))
    link = tmp_path / "link"
    target = root if case == "parent" else tmp_path / "external"
    if case != "parent":
        target.mkdir()
    output = link
    if case == "escape":
        link = root / "backend" / "link"
    elif case == "dangling":
        target = tmp_path / "absent"
    elif case == "loop":
        target = link
    try:
        link.symlink_to(target, target_is_directory=True)
    except OSError as error:
        pytest.skip(f"Symlinks unavailable on this platform: {error}")
    if case in ("parent", "escape", "loop"):
        output = link / "candidate"
    with pytest.raises(CandidateDataError, match="no symlinks"):
        paths.external_output(output)
    if case == "escape":
        assert list(target.iterdir()) == []


@pytest.mark.parametrize("contract", ["legacy-v1", "acceptance-v1"])
async def test_export_accepts_external_path_before_registry_or_database_access(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, contract: str
) -> None:
    monkeypatch.setenv("DATASET_HMAC_SECRET", "synthetic-test-secret-32-bytes-long")
    # Stop at the next boundary: this test must never connect to a database.
    engine = Mock(side_effect=RuntimeError("database boundary"))
    monkeypatch.setattr(exporter, "create_async_engine", engine)
    registry = Mock()
    monkeypatch.setattr(exporter, "verified_bytes", Mock(return_value=b"{}"))
    monkeypatch.setattr(SourceRegistry, "model_validate", Mock(return_value=registry))
    args = Namespace(
        output=tmp_path / "candidate",
        contract=contract,
        source_registry=tmp_path / "registry.json",
        source_registry_sha256="a" * 64,
    )
    with pytest.raises(RuntimeError, match="database boundary"):
        await exporter.run(args)
    engine.assert_called_once()
    if contract == "acceptance-v1":
        registry.index.assert_called_once()


@pytest.mark.parametrize("contract", ["legacy-v1", "acceptance-v1"])
async def test_export_rejects_monorepo_sibling_before_database_access(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, contract: str
) -> None:
    root, module = source_tree(tmp_path, monorepo=True)
    monkeypatch.setattr(paths, "__file__", str(module))
    monkeypatch.setenv("DATASET_HMAC_SECRET", "synthetic-test-secret-32-bytes-long")
    engine = Mock()
    monkeypatch.setattr(exporter, "create_async_engine", engine)
    with pytest.raises(CandidateDataError, match="outside"):
        await exporter.run(Namespace(output=root / "frontend" / "candidate", contract=contract))
    engine.assert_not_called()
