import asyncio
from datetime import timedelta
from uuid import UUID

import httpx
import pytest
from sqlalchemy import func, select
from sqlalchemy.dialects import postgresql
from sqlalchemy.ext.asyncio import AsyncSession, async_sessionmaker

from app.db.session import get_db
from app.main import app
from app.models import Intervention, UsageMetric
from app.services import metrics
from tests.integration.test_old_metrics import authorization, metric_payload
from tests.integration.test_old_metrics import owned_context as owned_context

pytestmark = pytest.mark.integration


async def test_concurrent_distinct_metrics_cannot_exceed_last_daily_slot(
    client: httpx.AsyncClient,
    integration_engine,
    session_factory,
    owned_context,
    monkeypatch,
) -> None:
    h = owned_context
    headers = authorization(h.token)
    path = "/api/v1/usage-metrics"

    # Límite de dos intervenciones en una ventana de 24 horas.
    preference_response = await client.put(
        "/api/v1/profiles/me/intervention-preferences",
        headers=headers,
        json={
            "time_zone": "UTC",
            "max_per_24_hours": 2,
        },
    )
    assert preference_response.status_code == 200

    def valid_metric(end):
        # Ventanas consecutivas de cinco minutos, sin solapamientos.
        return metric_payload(
            end,
            intention_id=h.intention_id,
            window_start=(end - timedelta(minutes=5)).isoformat(),
            observed_duration_seconds=300,
            opening_count=4,
        )

    # La primera intervención ocupa una de las dos plazas.
    initial_payload = valid_metric(h.now - timedelta(minutes=10))
    initial_response = await client.post(
        path,
        headers=headers,
        json=initial_payload,
    )

    assert initial_response.status_code == 201
    assert initial_response.json()["intervention"] is not None

    async with session_factory() as session:
        initial_count = await session.scalar(
            select(func.count(Intervention.id)).where(Intervention.profile_id == h.profile_id)
        )
    assert initial_count == 1

    # Ambas solicitudes tienen identificadores y ventanas diferentes.
    first_payload = valid_metric(h.now - timedelta(minutes=5))
    second_payload = valid_metric(h.now)

    assert first_payload["client_metric_id"] != second_payload["client_metric_id"]
    assert first_payload["window_end"] == second_payload["window_start"]

    first_has_lock = asyncio.Event()
    second_requested_lock = asyncio.Event()

    lock_events = []
    rate_counts = []
    original_resolve_context = metrics._resolve_context

    async def hold_first_after_lock(db, profile_id, payload):
        # Solo la primera solicitud llega aquí inicialmente.
        # Ya adquirió SELECT ... FOR UPDATE sobre el perfil.
        if not first_has_lock.is_set():
            first_has_lock.set()
            await asyncio.wait_for(
                second_requested_lock.wait(),
                timeout=10,
            )

        return await original_resolve_context(db, profile_id, payload)

    class TrackingSession(AsyncSession):
        async def scalar(self, statement, *args, **kwargs):
            sql = str(statement.compile(dialect=postgresql.dialect()))

            is_profile_lock = "FROM anonymous_profiles" in sql and sql.endswith("FOR UPDATE")
            is_rate_count = "count(interventions.id)" in sql and "FROM interventions" in sql

            if is_profile_lock:
                lock_events.append((id(self), "requested"))

                requested = sum(event == "requested" for _, event in lock_events)
                if requested == 2:
                    second_requested_lock.set()

            result = await super().scalar(statement, *args, **kwargs)

            if is_profile_lock:
                lock_events.append((id(self), "acquired"))

            if is_rate_count:
                rate_counts.append((id(self), result))

            return result

        async def commit(self):
            lock_events.append((id(self), "commit_started"))
            await super().commit()

    # Las solicitudes concurrentes utilizan sesiones independientes
    # conectadas al PostgreSQL real de integración.
    concurrent_factory = async_sessionmaker(
        integration_engine,
        class_=TrackingSession,
        expire_on_commit=False,
    )

    async def concurrent_db():
        async with concurrent_factory() as session:
            yield session

    monkeypatch.setattr(
        metrics,
        "_resolve_context",
        hold_first_after_lock,
    )
    monkeypatch.setitem(
        app.dependency_overrides,
        get_db,
        concurrent_db,
    )

    tasks = []

    try:
        first_task = asyncio.create_task(
            client.post(
                path,
                headers=headers,
                json=first_payload,
            )
        )
        tasks.append(first_task)

        # Primera solicitud detenida con el lock adquirido.
        await asyncio.wait_for(first_has_lock.wait(), timeout=10)

        second_task = asyncio.create_task(
            client.post(
                path,
                headers=headers,
                json=second_payload,
            )
        )
        tasks.append(second_task)

        responses = await asyncio.wait_for(
            asyncio.gather(*tasks),
            timeout=30,
        )

    finally:
        for task in tasks:
            if not task.done():
                task.cancel()

        await asyncio.gather(
            *tasks,
            return_exceptions=True,
        )

    # Ambas métricas son válidas y se almacenan correctamente.
    assert [response.status_code for response in responses] == [201, 201]

    bodies = [response.json() for response in responses]

    assert all(body["replayed"] is False for body in bodies)
    assert all(body["metric"]["divergence_detected"] is True for body in bodies)

    # Solo una solicitud puede ocupar la última plaza.
    assert sum(body["intervention"] is not None for body in bodies) == 1

    # Se comprobaron dos locks reales y en sesiones distintas.
    requested = [session_id for session_id, event in lock_events if event == "requested"]
    acquired = [session_id for session_id, event in lock_events if event == "acquired"]

    assert len(requested) == 2
    assert len(acquired) == 2
    assert requested[0] != requested[1]

    # La segunda adquisición ocurre después de que la primera
    # transacción inicia su commit.
    assert lock_events.index((acquired[0], "commit_started")) < lock_events.index(
        (acquired[1], "acquired")
    )

    # La primera petición observa una intervención previa.
    # La segunda observa dos y debe abstenerse.
    assert [count for _, count in rate_counts] == [1, 2]

    # Verificar el estado efectivamente persistido en PostgreSQL.
    async with session_factory() as session:
        saved_metrics = list(
            await session.scalars(select(UsageMetric).where(UsageMetric.profile_id == h.profile_id))
        )

        saved_interventions = list(
            await session.scalars(
                select(Intervention).where(Intervention.profile_id == h.profile_id)
            )
        )

    assert len(saved_metrics) == 3
    assert len(saved_interventions) == 2

    response_metric_ids = {UUID(body["metric"]["id"]) for body in bodies}

    saved_metric_ids = {metric.id for metric in saved_metrics}

    assert response_metric_ids.issubset(saved_metric_ids)

    # Dos de las tres métricas tienen intervención: la inicial
    # y exactamente una de las dos solicitudes concurrentes.
    intervention_metric_ids = {intervention.usage_metric_id for intervention in saved_interventions}

    assert UUID(initial_response.json()["metric"]["id"]) in intervention_metric_ids

    assert len(intervention_metric_ids.intersection(response_metric_ids)) == 1

    # Criterio esencial de P-14.
    assert len(saved_interventions) <= 2
