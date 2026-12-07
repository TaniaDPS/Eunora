"""Resolve protected source roots independently of the working directory."""

import tomllib
from pathlib import Path

from app.ml.candidate import CandidateDataError


def protected_root() -> Path:
    """Recognize the monorepo or the standalone application copied into Docker.

    Anchor discovery to this module, never to a caller-controlled output or cwd.
    The project identity and package layout are required even without Git metadata.
    """
    try:
        module = Path(__file__).resolve(strict=True)
        application = module.parent.parent.parent
        if module.parent.parts[-2:] != ("app", "ml"):
            raise ValueError("Unknown package layout")
        project = tomllib.loads((application / "pyproject.toml").read_text(encoding="utf-8"))
        if project.get("project", {}).get("name") != "bienestar-digital-api":
            raise ValueError("Unknown project")
        root = application
        # Source archives need not include .git; recognize the monorepo layout too.
        if application.name == "backend" and (application.parent / "frontend").is_dir():
            root = application.parent
        for ancestor in (root, *root.parents):
            if (ancestor / ".git").exists():
                root = ancestor
                break
        if root == Path(root.anchor):
            raise ValueError("Filesystem root is not an application root")
        return root
    except (OSError, RuntimeError, ValueError, TypeError, AttributeError):
        raise CandidateDataError("Unable to determine the protected application root.") from None


def external_output(output: Path) -> Path:
    """Require an existing parent outside protected sources, without symlinks.

    Return the canonical destination so subsequent writes use the validated parent.
    Existing destinations are checked separately by each caller's overwrite policy.
    """
    root = protected_root()
    try:
        # Path.absolute() can erase missing/../ on Windows before validation.
        absolute = output if output.is_absolute() else Path.cwd() / output
        if any(path.is_symlink() for path in (absolute, *absolute.parents)):
            raise ValueError("Symlink destination")
        if not absolute.is_absolute() or any(not path.is_dir() for path in absolute.parents):
            raise ValueError("Missing or invalid parent")
        parent = absolute.parent.resolve(strict=True)
        resolved = absolute.resolve()
        if not parent.is_dir() or resolved.is_relative_to(root):
            raise ValueError("Protected or invalid destination")
        return resolved
    except (OSError, RuntimeError, ValueError):
        raise CandidateDataError(
            "Output must be outside the repository and protected application, "
            "with an existing parent and no symlinks."
        ) from None
