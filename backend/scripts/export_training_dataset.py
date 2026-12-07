"""Run with python -m scripts.export_training_dataset --output <new-directory>.

DATASET_HMAC_SECRET is required in the process environment (at least 32 bytes).
No secret command-line option is provided. No HTTP surface or model fitting.
"""

import argparse
import asyncio
import json
import os
import sys
from datetime import datetime
from pathlib import Path

from pydantic import SecretStr
from sqlalchemy import text
from sqlalchemy.ext.asyncio import async_sessionmaker, create_async_engine

from app.core.config import settings
from app.ml.acceptance import SourceRegistry
from app.ml.candidate import CandidateDataError, Pseudonymizer
from app.ml.export import CandidateQualityError, export_candidate_bundle
from app.ml.offline import read_json, verified_bytes
from app.ml.paths import external_output
from app.services.acceptance_dataset import iter_acceptance_rows, iter_accumulated_acceptance_rows
from app.services.training_dataset import iter_candidate_rows


async def run(args: argparse.Namespace) -> dict[str, object]:
    pseudonymizer = Pseudonymizer(SecretStr(os.environ.get("DATASET_HMAC_SECRET", "")))
    output = external_output(args.output)
    registry = None
    contract = getattr(args, "contract", "legacy-v1")
    accumulated_features = contract == "acceptance-v2"
    if contract in ("acceptance-v1", "acceptance-v2"):
        if args.source_registry is None or args.source_registry_sha256 is None:
            raise CandidateDataError("Acceptance export requires a trusted source registry.")
        registry = SourceRegistry.model_validate(
            read_json(verified_bytes(args.source_registry, args.source_registry_sha256))
        )
        registry.index()
    # Ignore DB_ECHO: SQL parameters can contain internal identifiers.
    engine = create_async_engine(settings.database_url, echo=False, hide_parameters=True)
    factory = async_sessionmaker(engine, expire_on_commit=False, autoflush=False)
    try:
        async with factory() as db, db.begin():
            await db.execute(text("SET TRANSACTION ISOLATION LEVEL REPEATABLE READ, READ ONLY"))
            as_of = await db.scalar(text("SELECT transaction_timestamp()"))
            if not isinstance(as_of, datetime):
                raise CandidateDataError("Unable to establish database snapshot time.")
            extract_acceptance = (
                iter_accumulated_acceptance_rows if accumulated_features else iter_acceptance_rows
            )
            return await export_candidate_bundle(
                extract_acceptance(
                    db,
                    pseudonymizer,
                    as_of=as_of,
                    batch_size=args.batch_size,
                    registry=registry,
                    data_origin=args.data_origin,
                )
                if registry is not None
                else iter_candidate_rows(
                    db, pseudonymizer, as_of=as_of, batch_size=args.batch_size
                ),
                output,
                overwrite=args.overwrite,
                allow_incomplete=args.allow_incomplete,
                generated_at=as_of,
                acceptance_origin=args.data_origin if registry is not None else None,
                source_registry_sha256=args.source_registry_sha256
                if registry is not None
                else None,
                accumulated_features=accumulated_features,
            )
    finally:
        await engine.dispose()


def main() -> int:
    parser = argparse.ArgumentParser(description="Build an offline BE-S19 candidate bundle.")
    parser.add_argument("--output", required=True, type=Path, help="Explicit new output directory")
    parser.add_argument(
        "--contract", choices=["legacy-v1", "acceptance-v1", "acceptance-v2"], default="legacy-v1"
    )
    parser.add_argument("--source-registry", type=Path)
    parser.add_argument("--source-registry-sha256")
    parser.add_argument(
        "--data-origin", choices=["verified_real", "synthetic"], default="verified_real"
    )
    parser.add_argument(
        "--batch-size", type=int, default=500, choices=range(1, 10_001), metavar="1..10000"
    )
    parser.add_argument("--overwrite", action="store_true", help="Replace an existing bundle")
    parser.add_argument(
        "--allow-incomplete",
        action="store_true",
        help="Publish a complete bundle even if minimum quality checks fail",
    )
    args = parser.parse_args()
    try:
        manifest = asyncio.run(run(args))
    except CandidateQualityError as error:
        print(json.dumps(error.manifest, sort_keys=True))
        return 2
    except Exception:
        # Do not print driver exceptions, connection details, paths or secrets.
        print(
            "Candidate export failed. No dataset contents or identifiers were logged.",
            file=sys.stderr,
        )
        return 1
    print(json.dumps(manifest, sort_keys=True))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
