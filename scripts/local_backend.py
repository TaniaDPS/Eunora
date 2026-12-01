import argparse
import os
import secrets
import subprocess
import time
import uuid
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
BACKEND = ROOT / "backend"
PYTHON = BACKEND / (".venv/Scripts/python.exe" if os.name == "nt" else ".venv/bin/python")


def run(mode):
    if (BACKEND / ".env").exists():
        raise SystemExit("El entorno controlado requiere backend/ sin archivo .env.")
    endpoint = (
        "npipe:////./pipe/dockerDesktopLinuxEngine"
        if os.name == "nt"
        else "unix:///var/run/docker.sock"
    )
    docker = ["docker", "--host", endpoint]
    name = f"eunora-local-{uuid.uuid4().hex}"
    database = "eunora_refactor_test" if mode in {"verify", "baseline"} else "eunora_refactor"
    keep = {
        "path",
        "systemroot",
        "windir",
        "temp",
        "tmp",
        "home",
        "userprofile",
        "localappdata",
        "appdata",
        "comspec",
        "pathext",
        "lang",
        "systemdrive",
    }
    env = {k: v for k, v in os.environ.items() if k.lower() in keep}
    env.update(
        APP_ENV="development" if mode in {"serve", "smoke"} else "test",
        POSTGRES_DB=database,
        TEST_POSTGRES_DB=database,
        POSTGRES_USER="eunora_local",
        POSTGRES_PASSWORD=secrets.token_hex(24),
        DATABASE_HOST="127.0.0.1",
        DEMO_ACCOUNT_PASSWORD=secrets.token_hex(12),
        RUN_INTEGRATION="1",
        CORS_ALLOWED_ORIGINS='["http://127.0.0.1:5173"]',
    )
    container = subprocess.check_output(
        [
            *docker,
            "run",
            "--rm",
            "-d",
            "--name",
            name,
            "--tmpfs",
            "/var/lib/postgresql/data",
            "-p",
            "127.0.0.1::5432",
            "-e",
            "POSTGRES_DB",
            "-e",
            "POSTGRES_USER",
            "-e",
            "POSTGRES_PASSWORD",
            "postgres:16-alpine",
        ],
        env=env,
        text=True,
    ).strip()
    env["EUNORA_POSTGRES_CONTAINER"] = container
    try:
        port = subprocess.check_output([*docker, "port", name, "5432/tcp"], text=True)
        env["DATABASE_PORT"] = port.strip().split(":")[-1]
        for _ in range(60):
            result = subprocess.run(
                [
                    *docker,
                    "exec",
                    name,
                    "pg_isready",
                    "-h",
                    "127.0.0.1",
                    "-U",
                    env["POSTGRES_USER"],
                    "-d",
                    database,
                ],
                capture_output=True,
            )
            if result.returncode == 0:
                break
            time.sleep(1)
        else:
            raise SystemExit("PostgreSQL local no está listo.")

        def module(*args):
            subprocess.run([str(PYTHON), "-m", *args], cwd=BACKEND, env=env, check=True)

        if mode in {"serve", "smoke"}:
            module("alembic", "upgrade", "head")
            if mode == "smoke":
                import browser_smoke

                browser_smoke.run(PYTHON, BACKEND, env)
                return
            module("scripts.serve_local")
        else:
            if mode == "verify":
                module("ruff", "check", "app", "scripts", "alembic", "tests")
                module("ruff", "format", "--check", "app", "scripts", "alembic", "tests")
                module("mypy", "app")
                module("scripts.export_api_inventory", "--check")
            module("pytest", "-q", "--tb=short")
    finally:
        subprocess.run([*docker, "stop", name], check=True, stdout=subprocess.DEVNULL)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("mode", choices=["serve", "verify", "baseline", "smoke"])
    run(parser.parse_args().mode)
