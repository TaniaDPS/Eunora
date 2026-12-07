"""BE-S26 transactions and migration guarantees on PostgreSQL, executed only in CI."""

from datetime import UTC, date, datetime, time
from types import SimpleNamespace
from uuid import UUID, uuid4

import pytest
import sqlalchemy as sa
from sqlalchemy.exc import IntegrityError

from alembic import command
from app.core.config import settings
from app.models import AgendaItem, AgendaReplanApplication
from app.services import agenda_planning as planning
from tests.integration.test_agenda import concurrent_requests, snapshot
from tests.integration.test_anonymous_flow import authorization, create_session
from tests.integration.test_legacy_category_migration import (
    migration_database as migration_database,
)
from tests.test_agenda import agenda_payload, create
from tests.test_agenda_planning import DAY, NOW, PATH, apply, preview, request_for, scenario

pytestmark = pytest.mark.integration


@pytest.fixture(autouse=True)
def planning_clock(monkeypatch):
    monkeypatch.setattr(planning, "utc_now", lambda: NOW)


async def setup(client):
    owner_id, token = await create_session(client)
    h = SimpleNamespace(client=client, owner=SimpleNamespace(headers=authorization(token)))
    meeting, project = await scenario(h)
    return owner_id, h, meeting, project


async def test_preview_is_read_only_exact_apply_owner_isolation_and_profile_cascade(
    client, session_factory
):
    owner_id, h, meeting, project = await setup(client)
    _, other = await create_session(client)
    async with session_factory() as db:
        before = (await db.get(AgendaItem, UUID(project["id"]))).updated_at
    result = await preview(h, request_for([project]))
    assert result["conflicts"] and result["status"] == "ready"
    async with session_factory() as db:
        assert (await db.get(AgendaItem, UUID(project["id"]))).updated_at == before
        assert (
            await db.scalar(
                sa.select(sa.func.count())
                .select_from(AgendaReplanApplication)
                .where(AgendaReplanApplication.profile_id == UUID(owner_id))
            )
            == 0
        )
    proposal = result["proposals"][0]
    assert (await apply(h, proposal, headers=authorization(other))).status_code == 404
    applied = await apply(h, proposal)
    assert applied.status_code == 201
    assert applied.json()["changes"] == proposal["moves"]
    item = (await client.get(PATH + "/items/" + project["id"], headers=h.owner.headers)).json()
    assert (item["start_time"], item["end_time"]) == ("11:00:00", "13:00:00")
    assert (
        await client.get(PATH + "/items/" + meeting["id"], headers=h.owner.headers)
    ).json() == meeting
    assert (await client.delete("/api/v1/profiles/me", headers=h.owner.headers)).status_code == 200
    async with session_factory() as db:
        assert await db.get(AgendaReplanApplication, UUID(applied.json()["id"])) is None
        assert await db.get(AgendaItem, UUID(project["id"])) is None


@pytest.mark.parametrize(
    "kind",
    ["replay", "different_uuid", "uuid_conflict", "manual_patch", "archive", "profile_delete"],
)
async def test_concurrent_apply_and_writes_do_not_lose_changes(
    client, session_factory, integration_engine, kind
):
    owner_id, h, meeting, project = await setup(client)
    proposals = (await preview(h, request_for([project])))["proposals"]
    body = {"client_application_id": str(uuid4()), "proposal": proposals[0]}
    apply_url = PATH + "/replanning/apply"
    if kind in {"replay", "different_uuid", "uuid_conflict"}:
        other = dict(body)
        if kind == "different_uuid":
            other["client_application_id"] = str(uuid4())
        elif kind == "uuid_conflict":
            other["proposal"] = proposals[1]
        requests = [("POST", apply_url, body), ("POST", apply_url, other)]
    else:
        url = PATH + "/items/" + (meeting["id"] if kind == "manual_patch" else project["id"])
        if kind == "manual_patch":
            write = ("PATCH", url, {"start_time": "10:00:00", "end_time": "12:00:00"})
        elif kind == "archive":
            write = ("DELETE", url, None)
        else:
            write = ("DELETE", "/api/v1/profiles/me", None)
        requests = [("POST", apply_url, body), write]
    responses = await concurrent_requests(
        client, session_factory, integration_engine, owner_id, h.owner.headers, requests
    )
    codes = sorted(r.status_code for r in responses)
    if kind == "replay":
        assert codes == [200, 201]
        assert responses[0].json() == responses[1].json()
    elif kind in {"different_uuid", "uuid_conflict"}:
        assert codes == [201, 409]
    else:
        assert responses[0].status_code in ({201, 404} if kind == "profile_delete" else {201, 409})
        assert responses[1].status_code == (204 if kind == "archive" else 200)
        if kind == "manual_patch":
            item = (
                await client.get(PATH + "/items/" + meeting["id"], headers=h.owner.headers)
            ).json()
            assert (item["start_time"], item["end_time"]) == ("10:00:00", "12:00:00")
    async with session_factory() as db:
        count = await db.scalar(
            sa.select(sa.func.count())
            .select_from(AgendaReplanApplication)
            .where(AgendaReplanApplication.profile_id == UUID(owner_id))
        )
        assert count == (
            0
            if kind == "profile_delete"
            else 1
            if kind in {"replay", "different_uuid", "uuid_conflict"}
            else int(responses[0].status_code == 201)
        )


async def test_failure_after_agenda_flush_rolls_back_all_moves_and_receipt(
    client, session_factory, integration_engine
):
    _, h, _, project = await setup(client)
    second = await create(
        h,
        agenda_payload(
            scheduled_date=DAY, time_zone="UTC", start_time="12:00:00", end_time="13:00:00"
        ),
    )
    proposal = (await preview(h, request_for([project, second])))["proposals"][0]
    observed = []

    def fail_receipt(_conn, _cursor, sql, *_args):
        if sql.startswith("UPDATE agenda_items"):
            observed.append(sql)
        if sql.startswith("INSERT INTO agenda_replan_applications"):
            raise IntegrityError("injected receipt failure", {}, Exception("injected"))

    sa.event.listen(integration_engine.sync_engine, "before_cursor_execute", fail_receipt)
    try:
        response = await apply(h, proposal)
        assert response.status_code == 409
        assert "injected" not in response.text
    finally:
        sa.event.remove(integration_engine.sync_engine, "before_cursor_execute", fail_receipt)
    assert observed
    async with session_factory() as db:
        item = await db.get(AgendaItem, UUID(project["id"]))
        assert (item.start_time, item.end_time) == (time(9), time(11))
        second_item = await db.get(AgendaItem, UUID(second["id"]))
        assert (second_item.start_time, second_item.end_time) == (time(12), time(13))
        assert (
            await db.scalar(
                sa.select(sa.func.count())
                .select_from(AgendaReplanApplication)
                .where(AgendaReplanApplication.profile_id == item.profile_id)
            )
            == 0
        )


def test_migration_preserves_agenda_and_prior_data_and_receipt_constraints(migration_database):
    database = migration_database
    command.upgrade(database.config, "20261102_0011")
    owner, other, agenda_id = uuid4(), uuid4(), uuid4()
    profiles = sa.Table("anonymous_profiles", sa.MetaData(), autoload_with=database.engine)
    agenda = sa.Table("agenda_items", sa.MetaData(), autoload_with=database.engine)
    with database.engine.begin() as db:
        db.execute(
            profiles.insert(),
            [{"id": owner, "improvement_areas": []}, {"id": other, "improvement_areas": []}],
        )
        db.execute(
            agenda.insert().values(
                id=agenda_id,
                profile_id=owner,
                client_agenda_item_id=uuid4(),
                source_kind="personal_activity",
                label_kind="custom_local",
                scheduled_date=date(2030, 1, 2),
                start_time=time(9),
                end_time=time(11),
                time_zone="UTC",
                position=0,
                creation_fingerprint="0" * 64,
            )
        )
    tables = [
        name for name in sa.inspect(database.engine).get_table_names() if name != "alembic_version"
    ]
    before = snapshot(database.engine, tables)
    command.upgrade(database.config, "head")
    command.check(database.config)
    assert snapshot(database.engine, tables) == before
    inspector = sa.inspect(database.engine)
    assert "ix_replan_profile_applied" in {
        i["name"] for i in inspector.get_indexes("agenda_replan_applications")
    }
    assert "uq_replan_profile_client" in {
        u["name"] for u in inspector.get_unique_constraints("agenda_replan_applications")
    }
    receipt = sa.Table("agenda_replan_applications", sa.MetaData(), autoload_with=database.engine)
    values = dict(
        id=uuid4(),
        profile_id=owner,
        client_application_id=uuid4(),
        creation_fingerprint="1" * 64,
        changes=[],
        applied_at=datetime.now(UTC),
    )
    with database.engine.begin() as db:
        db.execute(receipt.insert().values(**values))
        db.execute(receipt.insert().values(**{**values, "id": uuid4(), "profile_id": other}))
    for changes in (
        {"id": uuid4()},
        {"id": uuid4(), "profile_id": uuid4(), "client_application_id": uuid4()},
    ):
        with pytest.raises(IntegrityError), database.engine.begin() as db:
            db.execute(receipt.insert().values(**{**values, **changes}))
    command.downgrade(database.config, "20261102_0011")
    assert snapshot(database.engine, tables) == before
    command.upgrade(database.config, "head")
    command.check(database.config)
    assert snapshot(database.engine, tables) == before


def test_empty_installation_and_reupgrade_match_models(migration_database):
    command.upgrade(migration_database.config, "head")
    command.check(migration_database.config)
    with migration_database.engine.connect() as db:
        assert (
            db.scalar(sa.text("SELECT version_num FROM alembic_version"))
            == settings.expected_db_revision
            == "20261207_0030"
        )
