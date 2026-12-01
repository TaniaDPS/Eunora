"""Generate the documented API inventory, or check that it matches OpenAPI.

Run from the repository root with python -m scripts.export_api_inventory [--check].
No database connection, migrations or application lifespan is started.
"""

import argparse
from pathlib import Path

from app.main import app

METHODS = ("get", "post", "put", "patch", "delete", "options", "head", "trace")
DEFAULT_OUTPUT = Path(__file__).resolve().parents[1] / "docs" / "api-inventory.md"


def render_inventory() -> str:
    schema = app.openapi()
    rows: list[str] = []
    protected = 0
    optional = 0
    for path, operations in sorted(schema["paths"].items()):
        for method in METHODS:
            if method not in operations:
                continue
            operation = operations[method]
            security = operation.get("security", schema.get("security", []))
            if not security:
                access = "Pública"
            elif {} in security:
                access = "Opcional"
                optional += 1
            else:
                access = "Requerida"
                protected += 1
            responses = ", ".join(sorted(operation["responses"]))
            operation_id = operation["operationId"]
            rows.append(
                f"| {method.upper()} | `{path}` | {access} | {responses} | `{operation_id}` |"
            )
    public = len(rows) - protected - optional
    header = [
        "# Inventario generado de la API",
        "",
        "Generado desde `app.main.app.openapi()`. No editar manualmente.",
        "Regenerar: `python -m scripts.export_api_inventory`.",
        "Comprobar sin escribir: `python -m scripts.export_api_inventory --check`.",
        "",
        f"Operaciones: **{len(rows)}**. Autenticación requerida: **{protected}**. "
        f"Públicas: **{public}**. Autenticación opcional: **{optional}**.",
        "",
        "Solo incluye operaciones publicadas en OpenAPI. `/metrics` es una ruta operativa",
        "adicional con autenticación propia, excluida del esquema; documentación y rutas",
        "automáticas del framework tampoco se cuentan como operaciones de producto.",
        "Los estados HTTP son los declarados en el contrato, no resultados de ejecución.",
        "Este inventario no acredita integración Android ni porcentaje de la aplicación.",
        "",
        "| Método | Ruta | Autenticación | Estados HTTP | Operation ID |",
        "| --- | --- | --- | --- | --- |",
    ]
    return "\n".join([*header, *rows, ""])


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="Fail on missing or stale inventory")
    parser.add_argument("--output", type=Path, default=DEFAULT_OUTPUT)
    args = parser.parse_args()
    content = render_inventory()
    if args.check:
        if not args.output.is_file() or args.output.read_text(encoding="utf-8") != content:
            print("API inventory is missing or stale; run python -m scripts.export_api_inventory.")
            return 1
        print("API inventory matches OpenAPI.")
        return 0
    args.output.write_text(content, encoding="utf-8", newline="\n")
    print("API inventory generated.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
