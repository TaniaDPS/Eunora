from datetime import timedelta
from types import SimpleNamespace
from uuid import UUID, uuid4

import pytest
from sqlalchemy import delete

from app.domain.enums import ConsentType
from app.models import ConsentEvent, Intention, Intervention, InterventionResponseEvent, UsageMetric
from tests.test_owner_isolation import NOW, assert_no_writes, snapshot
from tests.test_owner_isolation import owners_client as owners_client

COLLECTIONS = {
    "intentions": ("/intentions", Intention, "intention", "starts_at", True, "IntentionRead"),
    "metrics": ("/usage-metrics", UsageMetric, "metric", "window_end", True, "UsageMetricRead"),
    "interventions": (
        "/interventions",
        Intervention,
        "intervention",
        "generated_at",
        True,
        "InterventionRead",
    ),
    "consents": (
        "/privacy/consent-events",
        ConsentEvent,
        "consents",
        "occurred_at",
        True,
        "ConsentEventRead",
    ),
    "responses": (
        "/interventions/{intervention_id}/responses",
        InterventionResponseEvent,
        "response",
        "responded_at",
        False,
        "InterventionResponseEventRead",
    ),
}


def values_of(entity):
    return {column.key: getattr(entity, column.key) for column in entity.__table__.columns}


def new_metric(store, owner):
    metric = UsageMetric(**{**values_of(owner.metric), "id": uuid4(), "client_metric_id": uuid4()})
    store.add(metric)
    store.flush()
    return metric


def new_intervention(store, owner):
    metric = new_metric(store, owner)
    intervention = Intervention(
        **{**values_of(owner.intervention), "id": uuid4(), "usage_metric_id": metric.id}
    )
    store.add(intervention)
    store.flush()
    return intervention


@pytest.fixture(params=list(COLLECTIONS))
def paginated_collection(owners_client, request):
    h = owners_client
    key = request.param
    path, model, attribute, date_field, descending, _ = COLLECTIONS[key]
    own, other = h.owners
    h.store.execute(delete(model))
    h.store.commit()

    def seed(owner, count, first_id, parent_id=None):
        template = getattr(owner, attribute)
        if key == "consents":
            template = template[0]
        seeded = []
        # Insert ties in an order that is neither ascending nor descending by UUID.
        for index in sorted(range(count), key=lambda number: (number // 3, (number + 1) % 3)):
            timestamp = NOW - timedelta(days=1) + timedelta(seconds=index // 3)
            values = {
                **values_of(template),
                "id": UUID(int=first_id + index),
                date_field: timestamp,
            }
            if key == "intentions":
                values["ends_at"] = timestamp + timedelta(hours=1)
            elif key == "metrics":
                values["client_metric_id"] = uuid4()
                values["window_start"] = timestamp - timedelta(minutes=10)
            elif key == "interventions":
                values["usage_metric_id"] = new_metric(h.store, owner).id
            elif key == "responses":
                values["client_response_id"] = uuid4()
                values["intervention_id"] = parent_id or owner.intervention_id
            h.store.add(model(**values))
            seeded.append((timestamp, values["id"]))
        h.store.commit()
        return [str(row_id) for _, row_id in sorted(seeded, reverse=descending)]

    expected = seed(own, 153 if key == "consents" else 53, 1_000)
    foreign = seed(other, 157 if key == "consents" else 57, 2_000)
    if key == "responses":
        sibling = new_intervention(h.store, own)
        seed(own, 5, 3_000, sibling.id)
    return SimpleNamespace(
        h=h,
        key=key,
        path="/api/v1" + path.format(intervention_id=own.intervention_id),
        model=model,
        expected=expected,
        foreign=foreign,
    )


def assert_page(response, expected, total, limit, offset):
    assert response.status_code == 200
    assert isinstance(response.json(), list)
    assert [item["id"] for item in response.json()] == expected
    assert response.headers["X-Total-Count"] == str(total)
    assert response.headers["X-Limit"] == str(limit)
    assert response.headers["X-Offset"] == str(offset)


async def test_default_collection_size_and_array_contract(paginated_collection):
    p = paginated_collection
    h = p.h
    before = snapshot(h.store)
    fetched = []

    def scalars(statement):
        rows = list(h.store.scalars(statement))
        fetched.append(len(rows))
        return rows

    h.db.scalars.side_effect = scalars

    for _ in range(2):
        response = await h.client.get(
            p.path,
            headers=h.owners[0].headers,
        )

        assert_page(
            response,
            p.expected[:50],
            len(p.expected),
            50,
            0,
        )

    assert fetched == [50, 50]
    assert_no_writes(h, before)


async def test_custom_pages_cover_all_rows_once_in_stable_order(paginated_collection):
    p = paginated_collection
    h = p.h
    seen = []
    for offset in range(0, len(p.expected), 7):
        response = await h.client.get(
            p.path, headers=h.owners[0].headers, params={"limit": 7, "offset": offset}
        )
        assert_page(response, p.expected[offset : offset + 7], len(p.expected), 7, offset)
        seen.extend(item["id"] for item in response.json())
    assert seen == p.expected
    assert len(set(seen)) == len(p.expected)
    assert set(seen).isdisjoint(p.foreign)


async def test_maximum_limit_is_accepted_with_nonzero_offset(paginated_collection):
    p = paginated_collection
    response = await p.h.client.get(
        p.path, headers=p.h.owners[0].headers, params={"limit": 100, "offset": 1}
    )
    assert_page(response, p.expected[1:101], len(p.expected), 100, 1)


async def test_total_and_page_ignore_client_supplied_owner(paginated_collection):
    p = paginated_collection
    h = p.h
    for index, expected in enumerate((p.expected, p.foreign)):
        own, other = h.owners[index], h.owners[1 - index]
        path = COLLECTIONS[p.key][0].format(intervention_id=own.intervention_id)
        response = await h.client.get(
            "/api/v1" + path,
            headers=own.headers,
            params={"limit": 1, "offset": 1, "profile_id": str(other.profile_id)},
        )
        assert_page(response, expected[1:2], len(expected), 1, 1)


async def test_empty_owned_collection_has_zero_total_despite_foreign_rows(
    paginated_collection,
):
    p = paginated_collection
    h = p.h
    own = h.owners[0]

    statement = delete(p.model).where(p.model.profile_id == own.profile_id)

    if p.key == "responses":
        statement = statement.where(p.model.intervention_id == own.intervention_id)

    h.store.execute(statement)
    h.store.commit()

    response = await h.client.get(
        p.path,
        headers=own.headers,
    )

    assert_page(response, [], 0, 50, 0)


@pytest.mark.parametrize("offset_kind", ["end", "far", "maximum"])
async def test_offsets_outside_collection_return_empty_page_with_total(
    paginated_collection, offset_kind
):
    p = paginated_collection
    offset = {"end": len(p.expected), "far": 1_000, "maximum": 2_147_483_647}[offset_kind]
    response = await p.h.client.get(
        p.path, headers=p.h.owners[0].headers, params={"offset": offset}
    )
    assert_page(response, [], len(p.expected), 50, offset)


@pytest.mark.parametrize("paginated_collection", ["consents"], indirect=True)
@pytest.mark.parametrize("actor", [0, 1])
async def test_consent_history_is_complete_and_scoped_to_owner(
    paginated_collection,
    actor,
):
    p = paginated_collection
    h = p.h

    own, other = h.owners[actor], h.owners[1 - actor]
    expected = p.expected if actor == 0 else p.foreign

    before = snapshot(h.store)
    seen = []

    assert len(expected) > 100

    for offset in range(0, len(expected), 100):
        response = await h.client.get(
            p.path,
            headers=own.headers,
            params={
                "limit": 100,
                "offset": offset,
                "profile_id": str(other.profile_id),
            },
        )

        assert_page(
            response,
            expected[offset : offset + 100],
            len(expected),
            100,
            offset,
        )

        seen.extend(item["id"] for item in response.json())

    assert seen == expected
    assert len(set(seen)) == len(expected)
    assert set(seen).isdisjoint(p.foreign if actor == 0 else p.expected)

    assert_no_writes(h, before)


@pytest.mark.parametrize("paginated_collection", ["consents"], indirect=True)
@pytest.mark.parametrize(
    "params,limit,offset",
    [
        ({"limit": 7}, 7, 0),
        ({"limit": 100}, 100, 0),
        ({"offset": 7}, 50, 7),
        ({"offset": 0}, 50, 0),
    ],
)
async def test_consent_history_pagination_with_only_one_parameter(
    paginated_collection, params, limit, offset
):
    p = paginated_collection
    response = await p.h.client.get(p.path, headers=p.h.owners[0].headers, params=params)
    assert_page(response, p.expected[offset : offset + limit], 153, limit, offset)


@pytest.mark.parametrize("params", [{}, {"limit": 7}, {"offset": 0}])
@pytest.mark.parametrize("authorized_header", [None, "Bearer invalid"])
async def test_consent_history_never_exposes_headers_for_unauthorized_requests(
    owners_client, params, authorized_header
):
    h = owners_client
    before = snapshot(h.store)
    response = await h.client.get(
        "/api/v1/privacy/consent-events",
        params=params,
        headers={"Authorization": authorized_header} if authorized_header else {},
    )
    assert response.status_code == 401
    assert response.headers["WWW-Authenticate"] == "Bearer"
    assert all(name not in response.headers for name in ("X-Total-Count", "X-Limit", "X-Offset"))
    assert h.db.scalar.await_count == (1 if authorized_header else 0)
    h.db.scalars.assert_not_awaited()
    assert_no_writes(h, before)


@pytest.mark.parametrize(
    "params", [{"limit": ""}, {"offset": ""}, {"limit": "null"}, {"offset": "null"}]
)
async def test_empty_or_null_consent_pagination_parameters_are_invalid(owners_client, params):
    h = owners_client
    response = await h.client.get(
        "/api/v1/privacy/consent-events", headers=h.owners[0].headers, params=params
    )
    assert response.status_code == 422
    assert "X-Total-Count" not in response.headers
    h.db.scalars.assert_not_awaited()


@pytest.mark.parametrize("collection", list(COLLECTIONS))
@pytest.mark.parametrize(
    "params",
    [
        {"limit": 0},
        {"limit": -1},
        {"limit": 101},
        {"limit": "invalid"},
        {"limit": "1.5"},
        {"offset": -1},
        {"offset": "invalid"},
        {"offset": "0.5"},
        {"offset": 2_147_483_648},
    ],
)
async def test_invalid_pagination_returns_422_without_reading_collection(
    owners_client, collection, params
):
    h = owners_client
    before = snapshot(h.store)
    path = COLLECTIONS[collection][0].format(intervention_id=h.owners[0].intervention_id)
    response = await h.client.get("/api/v1" + path, headers=h.owners[0].headers, params=params)
    assert response.status_code == 422
    assert response.json()["error"]["code"] == "validation_error"
    assert "X-Total-Count" not in response.headers
    h.db.scalars.assert_not_awaited()
    assert_no_writes(h, before)


@pytest.mark.parametrize("collection", list(COLLECTIONS))
async def test_pagination_never_exposes_totals_without_authentication(owners_client, collection):
    h = owners_client
    path = COLLECTIONS[collection][0].format(intervention_id=h.owners[0].intervention_id)
    response = await h.client.get("/api/v1" + path, params={"limit": 1, "offset": 1})
    assert response.status_code == 401
    assert response.headers["WWW-Authenticate"] == "Bearer"
    assert "X-Total-Count" not in response.headers
    h.db.scalar.assert_not_awaited()
    h.db.scalars.assert_not_awaited()


async def test_response_history_checks_parent_ownership_before_counting(owners_client):
    h = owners_client
    responses = [
        await h.client.get(
            f"/api/v1/interventions/{intervention_id}/responses",
            headers=h.owners[0].headers,
            params={"limit": 1, "offset": 1},
        )
        for intervention_id in (h.owners[1].intervention_id, uuid4())
    ]
    assert [response.status_code for response in responses] == [404, 404]
    assert responses[0].json() == responses[1].json()
    assert all("X-Total-Count" not in response.headers for response in responses)
    h.db.scalars.assert_not_awaited()


@pytest.mark.parametrize(
    "path,expected_length", [("/privacy/consents", len(ConsentType)), ("/exercises", 12)]
)
async def test_fixed_collections_preserve_full_response_without_pagination(
    owners_client, path, expected_length
):
    h = owners_client
    response = await h.client.get("/api/v1" + path, headers=h.owners[0].headers)
    assert response.status_code == 200
    assert len(response.json()) == expected_length
    assert "X-Total-Count" not in response.headers
    assert "X-Limit" not in response.headers
    assert "X-Offset" not in response.headers


def test_pagination_openapi_preserves_arrays_and_exposes_validated_parameters_and_headers():
    from app.main import app

    schema = app.openapi()
    for path, _, _, _, _, item_schema in COLLECTIONS.values():
        operation = schema["paths"]["/api/v1" + path]["get"]
        parameters = {
            parameter["name"]: parameter["schema"] for parameter in operation["parameters"]
        }
        assert parameters["limit"]["type"] == "integer"

        assert parameters["limit"]["default"] == 50
        assert parameters["offset"]["default"] == 0

        pagination_parameters = {
            parameter["name"]: parameter
            for parameter in operation["parameters"]
            if parameter["name"] in {"limit", "offset"}
        }

        assert set(pagination_parameters) == {"limit", "offset"}
        assert not pagination_parameters["limit"]["required"]
        assert not pagination_parameters["offset"]["required"]
        assert parameters["limit"]["minimum"] == 1
        assert parameters["limit"]["maximum"] == 100
        assert parameters["offset"]["type"] == "integer"
        assert parameters["offset"]["minimum"] == 0
        assert parameters["offset"]["maximum"] == 2_147_483_647
        response = operation["responses"]["200"]
        assert response["content"]["application/json"]["schema"]["type"] == "array"
        assert response["content"]["application/json"]["schema"]["items"] == {
            "$ref": f"#/components/schemas/{item_schema}"
        }
        assert set(response["headers"]) == {"X-Total-Count", "X-Limit", "X-Offset"}
        assert operation["security"] == [{"HTTPBearer": []}]
    for path in ("/privacy/consents", "/exercises"):
        assert not schema["paths"]["/api/v1" + path]["get"].get("parameters")
