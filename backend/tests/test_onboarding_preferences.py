from datetime import UTC, datetime, timedelta

import pytest

from tests.test_old_metrics import NOW, metric_payload
from tests.test_old_metrics import metric_client as metric_client
from tests.test_owner_isolation import owners_client as owners_client

PATH = "/api/v1/profiles/me/intervention-preferences"


async def test_partial_updates_preserve_other_controls_and_owner(owners_client):
    h = owners_client
    owner, other = h.owners
    body = {
        "suggestions_enabled": False,
        "support_style": "reflective",
        "intention_deviation_enabled": False,
        "notifications_enabled": True,
        "paused_until": (datetime.now(UTC) + timedelta(hours=2)).isoformat(),
        "quiet_start": "22:00:00",
        "quiet_end": "08:00:00",
        "time_zone": "America/Santiago",
        "max_per_24_hours": 3,
    }
    saved = await h.client.patch(PATH, headers=owner.headers, json=body)
    assert saved.status_code == 200
    result = await h.client.patch(PATH, headers=owner.headers, json={"max_per_24_hours": 2})
    assert result.status_code == 200
    assert result.json() == {
        **saved.json(),
        "max_per_24_hours": 2,
        "updated_at": result.json()["updated_at"],
    }
    other_read = await h.client.get(PATH, headers=other.headers)
    assert other_read.json()["suggestions_enabled"] is True
    assert other_read.json()["notifications_enabled"] is False
    # An older client's full PUT cannot re-enable additive controls it does not know.
    legacy = await h.client.put(PATH, headers=owner.headers, json={"max_per_24_hours": 4})
    assert legacy.status_code == 200
    assert legacy.json()["suggestions_enabled"] is False
    assert legacy.json()["support_style"] == "reflective"


@pytest.mark.parametrize(
    "body",
    [
        {"suggestions_enabled": "false"},
        {"notifications_enabled": 1},
        {"support_style": "unknown"},
        {"support_style": None},
        {"time_zone": "Invalid/Zone"},
        {"quiet_start": "22:00:00"},
        {"quiet_start": "22:00:00-03:00"},
        {"max_per_24_hours": 21},
        {"profile_id": "other"},
    ],
)
async def test_invalid_patch_does_not_write(owners_client, body):
    h = owners_client
    headers = h.owners[0].headers
    before = (await h.client.get(PATH, headers=headers)).json()
    assert (await h.client.patch(PATH, headers=headers, json=body)).status_code == 422
    assert (await h.client.get(PATH, headers=headers)).json() == before


@pytest.mark.parametrize(
    "field,value",
    [
        ("suggestions_enabled", False),
        ("intention_deviation_enabled", False),
        ("support_style", "disabled"),
    ],
)
async def test_disabled_support_blocks_generation_but_retains_metric(metric_client, field, value):
    h = metric_client
    setattr(h.db.get.return_value, field, value)
    response = await h.client.post(
        "/api/v1/usage-metrics", json=metric_payload(NOW, intention_id=str(h.intention.id))
    )
    assert response.status_code == 201
    assert response.json()["metric"]["divergence_detected"] is True
    assert response.json()["intervention"] is None


@pytest.mark.parametrize(
    "style,fragment", [("reflective", "relaciona"), ("practical", "pausa breve")]
)
async def test_support_style_changes_template_only(metric_client, style, fragment):
    h = metric_client
    h.db.get.return_value.support_style = style
    response = await h.client.post(
        "/api/v1/usage-metrics", json=metric_payload(NOW, intention_id=str(h.intention.id))
    )
    assert response.status_code == 201
    result = response.json()
    assert fragment in result["intervention"]["message"]
    assert result["intervention"]["reason_code"] == "category_divergence"
    assert result["metric"]["strategy_name"] == "rules"


async def test_delivery_veto_preserves_history(owners_client):
    h = owners_client
    headers = h.owners[0].headers
    history = (await h.client.get("/api/v1/interventions", headers=headers)).json()
    assert history
    await h.client.patch(PATH, headers=headers, json={"suggestions_enabled": False})
    response = await h.client.get("/api/v1/interventions?deliverable_only=true", headers=headers)
    assert response.status_code == 200
    assert response.json() == []
    assert response.headers["X-Total-Count"] == "0"
    assert (await h.client.get("/api/v1/interventions", headers=headers)).json() == history
