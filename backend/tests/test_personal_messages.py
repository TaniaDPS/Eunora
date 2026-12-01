import json
from uuid import UUID, uuid4

from app.main import app
from app.models import PersonalMessage
from tests.test_goals import create_goal
from tests.test_goals import h as h
from tests.test_guiding_intentions import payload as intention_payload
from tests.test_owner_isolation import owners_client as owners_client

PATH = "/api/v1/personal-messages"


async def create(h, content="Recuerda tus razones 🌱", headers=None, **options):
    response = await h.client.post(
        PATH,
        headers=headers or h.owner.headers,
        json={"content": content, "triggers": ["intervention"], **options},
    )
    assert response.status_code == 201, response.text
    return response.json()


async def test_crud_partial_patch_pagination_and_physical_delete(h):
    goal = await create_goal(h)
    intention = (
        await h.client.post(
            "/api/v1/guiding-intentions", headers=h.owner.headers, json=intention_payload()
        )
    ).json()
    first = await create(
        h,
        "  Mensaje personal\nCon otra línea.  ",
        triggers=["intention_deviation", "start"],
        intention_id=intention["id"],
        goal_id=goal["id"],
    )
    second = await create(h)
    assert set(first) == {
        "client_message_id",
        "id",
        "content",
        "created_at",
        "updated_at",
        "triggers",
        "active",
        "intention_id",
        "goal_id",
    }
    assert first["triggers"] == ["start", "intention_deviation"] and first["active"] is True
    assert first["intention_id"] == intention["id"] and first["goal_id"] == goal["id"]
    assert first["content"] == "  Mensaje personal\nCon otra línea.  "
    url = PATH + "/" + first["id"]
    assert (await h.client.get(url, headers=h.owner.headers)).json() == first
    assert (await h.client.patch(url, headers=h.owner.headers, json={})).json() == first
    page = await h.client.get(PATH, headers=h.owner.headers, params={"limit": 1, "offset": 1})
    assert page.json() == [first]
    assert page.headers["X-Total-Count"] == "2" and page.headers["X-Limit"] == "1"
    assert page.headers["X-Offset"] == "1"
    changed = await h.client.patch(
        url,
        headers=h.owner.headers,
        json={
            "content": "Otro mensaje",
            "active": False,
            "triggers": ["intervention"],
            "intention_id": None,
            "goal_id": None,
        },
    )
    assert changed.status_code == 200 and changed.json()["content"] == "Otro mensaje"
    assert changed.json()["active"] is False and changed.json()["triggers"] == ["intervention"]
    assert changed.json()["intention_id"] is None and changed.json()["goal_id"] is None
    assert (
        changed.json()["id"] == first["id"] and changed.json()["created_at"] == first["created_at"]
    )
    deleted = await h.client.delete(url, headers=h.owner.headers)
    assert deleted.status_code == 204 and deleted.content == b""
    assert h.store.get(PersonalMessage, UUID(first["id"])) is None
    assert (await h.client.get(url, headers=h.owner.headers)).status_code == 404
    assert (await h.client.get(PATH, headers=h.owner.headers)).json() == [second]


async def test_owner_isolation_uses_same_404_for_foreign_and_missing(h):
    own = await create(h)
    foreign = await create(h, headers=h.owners[1].headers)
    assert (await h.client.get(PATH, headers=h.owner.headers)).json() == [own]
    for method in ("GET", "PATCH", "DELETE"):
        responses = [
            await h.client.request(
                method,
                PATH + "/" + item_id,
                headers=h.owner.headers,
                **({"json": {"content": "Changed"}} if method == "PATCH" else {}),
            )
            for item_id in (foreign["id"], str(uuid4()))
        ]
        assert [r.status_code for r in responses] == [404, 404]
        assert responses[0].json() == responses[1].json()
    assert (await h.client.get(PATH, headers=h.owners[1].headers)).json() == [foreign]


async def test_invalid_content_and_client_owner_are_rejected_without_echo_or_mutation(h, caplog):
    item = await create(h)
    for invalid in ("", " \t\n", None, 123, "x" * 121, "PRIVATE_VALUE\x00"):
        response = await h.client.post(
            PATH, headers=h.owner.headers, json={"content": invalid, "triggers": ["intervention"]}
        )
        assert response.status_code == 422 and "PRIVATE_VALUE" not in response.text
    for body in (
        {"content": None},
        {"content": " \n"},
        {"owner_id": str(uuid4())},
        {"triggers": []},
        {"triggers": ["unknown"]},
        {"triggers": ["start", "start"]},
        {"triggers": None},
        {"active": None},
        {"active": "true"},
        {"intentionTitle": "PRIVATE_VALUE"},
        {"goalTitle": "PRIVATE_VALUE"},
    ):
        response = await h.client.patch(PATH + "/" + item["id"], headers=h.owner.headers, json=body)
        assert response.status_code == 422
        assert "PRIVATE_VALUE" not in response.text
    assert (await h.client.get(PATH, headers=h.owner.headers)).json() == [item]
    assert "PRIVATE_VALUE" not in caplog.text


async def test_relations_are_owned_and_rejected_before_any_patch_mutation(h):
    foreign_goal = await h.client.post(
        "/api/v1/goals",
        headers=h.owners[1].headers,
        json={"client_goal_id": str(uuid4()), "label_kind": "custom_local"},
    )
    foreign_intention = await h.client.post(
        "/api/v1/guiding-intentions", headers=h.owners[1].headers, json=intention_payload()
    )
    message = await create(h, "x" * 120)
    for field, foreign_id in (
        ("goal_id", foreign_goal.json()["id"]),
        ("intention_id", foreign_intention.json()["id"]),
    ):
        for method, url in (("POST", PATH), ("PATCH", PATH + "/" + message["id"])):
            results = [
                await h.client.request(
                    method,
                    url,
                    headers=h.owner.headers,
                    json={
                        "content": "Another",
                        "triggers": ["start"],
                        "active": False,
                        field: value,
                    },
                )
                for value in (foreign_id, str(uuid4()))
            ]
            assert [r.status_code for r in results] == [404, 404]
            assert results[0].json() == results[1].json()
    technical = await h.client.patch(
        PATH + "/" + message["id"],
        headers=h.owner.headers,
        json={"intention_id": str(h.owner.intention_id)},
    )
    assert technical.status_code == 404
    assert (await h.client.get(PATH, headers=h.owner.headers)).json() == [message]


def test_openapi_message_contract_is_separate_and_patch_omission_is_not_null():
    schema = app.openapi()
    operations = [
        op
        for path, methods in schema["paths"].items()
        if path.startswith(PATH)
        for op in methods.values()
    ]
    assert len(operations) == 5 and all(op["security"] == [{"HTTPBearer": []}] for op in operations)
    components = schema["components"]["schemas"]
    for name in ("PersonalMessageCreate", "PersonalMessagePatch", "PersonalMessageRead"):
        assert components[name]["additionalProperties"] is False
        assert "profile_id" not in components[name]["properties"]
    for field in ("content", "triggers", "active"):
        assert "null" not in json.dumps(components["PersonalMessagePatch"]["properties"][field])
    for field in ("intention_id", "goal_id"):
        assert "null" in json.dumps(components["PersonalMessagePatch"]["properties"][field])
    assert "content" not in schema["paths"][PATH + "/{message_id}"]["delete"]["responses"]["204"]
