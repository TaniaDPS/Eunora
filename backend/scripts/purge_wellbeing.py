"""Run daily: python -m scripts.purge_wellbeing (configured database only)."""

import argparse
import asyncio
import logging

from app.db.session import AsyncSessionFactory
from app.services.wellbeing import purge_expired


async def main(*, daily: bool = False) -> None:
    while True:
        try:
            async with AsyncSessionFactory() as db:
                await purge_expired(db)
        except Exception:
            if not daily:
                raise
            # No SQL parameters, profile identifiers or values in operational logs.
            logging.error("Wellbeing retention failed; retrying in one hour")
            await asyncio.sleep(3600)
            continue
        if not daily:
            return
        await asyncio.sleep(86400)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--daily", action="store_true")
    asyncio.run(main(daily=parser.parse_args().daily))
