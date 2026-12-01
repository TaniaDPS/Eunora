"""P-17: explicit retention, independent private ledger, restore quarantine.

Never log identities, hashes, paths or exported records. The ledger must be kept
outside database backups and access-controlled by the operator.
"""

import argparse
import asyncio
import json
import os
from datetime import datetime, timedelta
from pathlib import Path

from app.db.base import utc_now
from app.db.session import AsyncSessionFactory
from app.services.bundle_retention import purge_candidate_bundles, purge_managed_backups
from app.services.retention import apply_restore_restrictions, privacy_restrictions, purge_expired


async def run(args: argparse.Namespace) -> None:
    async with AsyncSessionFactory() as db:
        if args.restore_ledger is not None:
            if not args.confirm_quarantined_restore:
                raise ValueError("Restore must remain quarantined until reconciliation")
            ledger = json.loads(args.restore_ledger.read_text(encoding="utf-8"))
            if ledger["version"] != 1:
                raise ValueError("Unsupported ledger")
            generated = datetime.fromisoformat(ledger["generated_at"])
            if generated.tzinfo is None or not (
                utc_now() - timedelta(hours=24) <= generated <= utc_now()
            ):
                raise ValueError("Restore requires a fresh independent privacy ledger")
            await apply_restore_restrictions(db, ledger["restrictions"])
            return
        await purge_expired(db)
        restrictions = await privacy_restrictions(db)
        if args.export_ledger is not None:
            output = args.export_ledger.resolve()
            if output.is_relative_to(Path(__file__).resolve().parents[1]):
                raise ValueError("Private ledger must be outside the repository")
            content = {
                "version": 1,
                "generated_at": utc_now().isoformat(),
                "restrictions": restrictions,
            }
            descriptor = os.open(output, os.O_CREAT | os.O_EXCL | os.O_WRONLY, 0o600)
            with os.fdopen(descriptor, "w", encoding="utf-8") as stream:
                json.dump(content, stream)
                stream.flush()
                os.fsync(stream.fileno())
        if args.bundle_root is not None:
            purge_candidate_bundles(
                args.bundle_root, {row["subject_digest"] for row in restrictions}, now=utc_now()
            )
        if args.backup_root is not None:
            purge_managed_backups(args.backup_root, now=utc_now())


def main() -> int:
    parser = argparse.ArgumentParser(description="Private P-17 retention and restoration")
    parser.add_argument("--export-ledger", type=Path)
    parser.add_argument("--restore-ledger", type=Path)
    parser.add_argument("--confirm-quarantined-restore", action="store_true")
    parser.add_argument("--bundle-root", type=Path)
    parser.add_argument("--backup-root", type=Path)
    try:
        asyncio.run(run(parser.parse_args()))
    except Exception:
        print("Privacy maintenance failed; keep restored services quarantined.")
        return 1
    print("Privacy maintenance completed. No subject data was logged.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
