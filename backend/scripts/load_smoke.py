import argparse
import asyncio
import math
import secrets
from collections import Counter
from datetime import UTC, datetime, timedelta
from time import perf_counter
from urllib.parse import urlparse
from uuid import uuid4

import httpx


async def measure(url: str, count: int, concurrency: int) -> tuple[Counter[str], list[float]]:
    semaphore = asyncio.Semaphore(concurrency)
    statuses: Counter[str] = Counter()
    latencies_ms: list[float] = []

    async with httpx.AsyncClient(timeout=5.0, trust_env=False) as client:

        async def one_request() -> None:
            async with semaphore:
                started = perf_counter()
                try:
                    response = await client.get(url)
                    result = str(response.status_code)
                except httpx.HTTPError:
                    result = "network-error"
                latencies_ms.append((perf_counter() - started) * 1000)
                statuses[result] += 1

        await asyncio.gather(*(one_request() for _ in range(count)))

    return statuses, latencies_ms


async def measure_staging(
    base: str, count: int, concurrency: int
) -> tuple[Counter[str], list[float]]:
    """One disposable synthetic owner; no personal text or training consent."""
    statuses: Counter[str] = Counter()
    latencies: list[float] = []
    semaphore = asyncio.Semaphore(concurrency)
    token = "bd_" + secrets.token_urlsafe(32)
    now = datetime.now(UTC)
    async with httpx.AsyncClient(timeout=15, trust_env=False) as client:
        response = await client.post(
            base + "/sessions/anonymous",
            json={
                "client_session_token": token,
                "privacy_notice_acknowledged": True,
                "privacy_notice_version": "privacy-v1",
            },
        )
        response.raise_for_status()
        client.headers["Authorization"] = "Bearer " + token
        try:
            consent = await client.post(
                base + "/privacy/consent-events",
                json={
                    "consent_type": "usage_metrics_processing",
                    "action": "granted",
                    "notice_version": "consent-v1",
                },
            )
            consent.raise_for_status()
            intention = await client.post(
                base + "/intentions",
                json={
                    "category": "study",
                    "category_taxonomy_version": "categories-provisional-v1",
                    "starts_at": (now - timedelta(minutes=20)).isoformat(),
                    "ends_at": (now + timedelta(hours=1)).isoformat(),
                },
            )
            intention.raise_for_status()
            goal = await client.post(
                base + "/goals",
                json={
                    "client_goal_id": str(uuid4()),
                    "label_kind": "custom_local",
                },
            )
            goal.raise_for_status()
            goal_path = base + "/goals/" + goal.json()["id"]
            task = await client.post(
                goal_path + "/tasks",
                json={
                    "client_task_id": str(uuid4()),
                    "label_kind": "custom_local",
                },
            )
            task.raise_for_status()
            task_path = goal_path + "/tasks/" + task.json()["id"]
            reads = [
                base + "/profiles/me",
                base + "/goals",
                goal_path,
                goal_path + "/tasks",
                base + "/habits",
                base + "/agenda/items",
                base + "/focus-sessions",
                base + "/analytics/report?period=week&time_zone=UTC",
            ]

            async def one_request(index: int) -> None:
                async with semaphore:
                    started = perf_counter()
                    try:
                        kind = index % 10
                        if kind == 0:
                            result = await client.patch(
                                task_path, json={"is_completed": (index // 10) % 2 == 0}
                            )
                        elif kind == 9:
                            start = now - timedelta(minutes=10) + timedelta(seconds=index // 10 * 3)
                            result = await client.post(
                                base + "/usage-metrics",
                                json={
                                    "client_metric_id": str(uuid4()),
                                    "intention_id": intention.json()["id"],
                                    "observed_category": "social",
                                    "category_taxonomy_version": "categories-provisional-v1",
                                    "window_start": start.isoformat(),
                                    "window_end": (start + timedelta(seconds=1)).isoformat(),
                                    "observed_duration_seconds": 1,
                                    "opening_count": 1,
                                    "coverage_complete": True,
                                },
                            )
                        else:
                            result = await client.get(reads[kind - 1])
                        statuses[str(result.status_code)] += 1
                    except httpx.HTTPError:
                        statuses["network-error"] += 1
                    latencies.append((perf_counter() - started) * 1000)

            await asyncio.gather(*(one_request(index) for index in range(count)))
            metrics = await client.get(base + "/usage-metrics?limit=100")
            metrics.raise_for_status()
            if len(metrics.json()) != count // 10:
                raise RuntimeError("Synthetic metric integrity check failed")
            tasks = await client.get(goal_path + "/tasks")
            tasks.raise_for_status()
            if len(tasks.json()) != 1 or tasks.json()[0]["id"] != task.json()["id"]:
                raise RuntimeError("Synthetic task integrity check failed")
        finally:
            deleted = await client.delete(base + "/profiles/me")
            if deleted.status_code != 200:
                raise RuntimeError("Synthetic fixture cleanup failed")
            if (await client.get(base + "/sessions/me")).status_code != 401:
                raise RuntimeError("Deleted synthetic credential still authenticates")
    return statuses, latencies


def main() -> int:
    parser = argparse.ArgumentParser(description="Bounded local load smoke test")
    parser.add_argument("--url", default="http://127.0.0.1:8000/api/v1/ready")
    parser.add_argument("--requests", type=int, default=100)
    parser.add_argument("--concurrency", type=int, default=5)
    parser.add_argument("--max-p95-ms", type=float, default=1500.0)
    parser.add_argument("--staging-api", help="HTTPS Railway staging origin ending /api/v1")
    parser.add_argument("--confirm-staging", action="store_true")
    args = parser.parse_args()

    parsed = urlparse(args.staging_api or args.url)
    if args.staging_api:
        if (
            not args.confirm_staging
            or parsed.scheme != "https"
            or not (parsed.hostname or "").endswith(".up.railway.app")
            or "staging" not in (parsed.hostname or "")
            or parsed.path != "/api/v1"
            or parsed.username
            or parsed.password
            or parsed.query
            or parsed.fragment
            or parsed.port is not None
            or not 10 <= args.requests <= 1000
            or args.requests % 10
            or not 1 <= args.concurrency <= 20
            or args.concurrency > args.requests
            or not 0 < args.max_p95_ms <= 30_000
        ):
            parser.error("Explicit confirmed HTTPS Railway staging and bounded load required")
        try:
            statuses, latencies = asyncio.run(
                measure_staging(args.staging_api, args.requests, args.concurrency)
            )
        except Exception:
            print("FAILED: staging setup, integrity or cleanup; no credentials were logged")
            return 1
        p95 = sorted(latencies)[math.ceil(len(latencies) * 0.95) - 1]
        print("Synthetic fixture: one owner, ten request types, no training consent")
        print(
            f"Requests: {args.requests}; concurrency: {args.concurrency}; "
            f"statuses: {dict(statuses)}"
        )
        print(f"Average: {sum(latencies) / len(latencies):.1f} ms; p95: {p95:.1f} ms")
        passed = set(statuses) <= {"200", "201"} and p95 <= args.max_p95_ms
        print("PASS: integrity and cleanup verified" if passed else "FAILED: status or latency")
        return 0 if passed else 1
    if (
        parsed.scheme != "http"
        or parsed.hostname not in {"localhost", "127.0.0.1", "::1"}
        or parsed.path not in {"/api/v1/health", "/api/v1/ready"}
        or parsed.username is not None
        or parsed.password is not None
        or parsed.query
        or parsed.fragment
        or not 1 <= args.requests <= 1000
        or not 1 <= args.concurrency <= 20
        or args.concurrency > args.requests
        or not 0 < args.max_p95_ms <= 30_000
    ):
        parser.error("Only bounded local health/readiness smoke tests are allowed")

    statuses, latencies = asyncio.run(measure(args.url, args.requests, args.concurrency))
    sorted_times = sorted(latencies)
    p95_ms = sorted_times[math.ceil(len(sorted_times) * 0.95) - 1]
    print(f"HTTP statuses: {dict(statuses)}")
    print(f"Average latency: {sum(latencies) / len(latencies):.1f} ms")
    print(f"p95 latency: {p95_ms:.1f} ms")

    if statuses != Counter({"200": args.requests}) or p95_ms > args.max_p95_ms:
        print("FAILED: non-200 response or exceeded exploratory p95 threshold")
        return 1

    print("PASS: bounded local smoke test")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
