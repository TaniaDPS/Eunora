import json
import os
import re
import subprocess


def require_local_database(
    host: str, port: int, database: str, container: str, override: str
) -> None:
    if (
        host != "127.0.0.1"
        or database not in {"eunora_refactor", "eunora_refactor_test", "bienestar_test"}
        or not re.fullmatch(r"[a-f0-9]{64}", container)
        or override
        or any(os.getenv(key) for key in ("PGHOSTADDR", "PGSERVICE", "PGSERVICEFILE"))
    ):
        raise ValueError("Run this operation through the isolated PostgreSQL runner")
    endpoint = (
        "npipe:////./pipe/dockerDesktopLinuxEngine"
        if os.name == "nt"
        else "unix:///var/run/docker.sock"
    )
    docker = ["docker", "--host", endpoint]
    binding = subprocess.check_output([*docker, "port", container, "5432/tcp"], text=True).strip()
    if binding != f"127.0.0.1:{port}":
        raise ValueError("PostgreSQL port does not belong to the supplied container")
    template = "{{.Config.Image}} {{.State.Running}} {{json .HostConfig.Tmpfs}}"
    metadata = (
        subprocess.check_output([*docker, "inspect", "--format", template, container], text=True)
        .strip()
        .split(" ", 2)
    )
    image, running, mounts = metadata
    if (
        image != "postgres:16-alpine"
        or running != "true"
        or "/var/lib/postgresql/data" not in (json.loads(mounts) or {})
    ):
        raise ValueError("Expected a running PostgreSQL container with ephemeral data")
