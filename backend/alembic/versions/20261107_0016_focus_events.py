"""Owned focus events and optional sources, without inventing legacy timing.

Revision ID: 20261107_0016
Revises: 20261107_0015
"""

from collections.abc import Sequence

import sqlalchemy as sa

from alembic import op

revision: str = "20261107_0016"
down_revision: str | None = "20261107_0015"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    op.create_unique_constraint("uq_focus_id_profile", "focus_sessions", ["id", "profile_id"])
    op.create_unique_constraint("uq_agenda_id_profile", "agenda_items", ["id", "profile_id"])
    op.add_column("focus_sessions", sa.Column("timing_version", sa.String(20), nullable=True))
    op.create_check_constraint(
        "ck_focus_timing_version",
        "focus_sessions",
        "timing_version IS NULL OR timing_version IN ('focus-v1', 'legacy-partial')",
    )
    for name, table in (("goal_task", "goal_tasks"), ("agenda_item", "agenda_items")):
        op.add_column("focus_sessions", sa.Column(f"{name}_id", sa.Uuid(), nullable=True))
        constraint = "fk_focus_owned_task" if name == "goal_task" else "fk_focus_owned_agenda"
        op.create_foreign_key(
            constraint,
            "focus_sessions",
            table,
            [f"{name}_id", "profile_id"],
            ["id", "profile_id"],
            ondelete="NO ACTION",
        )
    op.create_check_constraint(
        "ck_focus_single_source", "focus_sessions", "goal_task_id IS NULL OR agenda_item_id IS NULL"
    )
    op.create_table(
        "focus_events",
        sa.Column("id", sa.Uuid(), primary_key=True),
        sa.Column("profile_id", sa.Uuid(), nullable=False),
        sa.Column("focus_session_id", sa.Uuid(), nullable=False),
        sa.Column("client_event_id", sa.Uuid(), nullable=False),
        sa.Column("sequence", sa.Integer(), nullable=False),
        sa.Column("action", sa.String(20), nullable=False),
        sa.Column("phase_after", sa.String(20), nullable=False),
        sa.Column("occurred_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("received_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("payload_fingerprint", sa.String(64), nullable=False),
        sa.ForeignKeyConstraint(["profile_id"], ["anonymous_profiles.id"], ondelete="CASCADE"),
        sa.ForeignKeyConstraint(
            ["focus_session_id", "profile_id"],
            ["focus_sessions.id", "focus_sessions.profile_id"],
            name="fk_focus_event_owned_session",
            ondelete="CASCADE",
        ),
        sa.UniqueConstraint("profile_id", "client_event_id", name="uq_focus_event_profile_client"),
        sa.UniqueConstraint("focus_session_id", "sequence", name="uq_focus_event_sequence"),
        sa.CheckConstraint("sequence >= 1", name="ck_focus_event_sequence"),
        sa.CheckConstraint(
            "action IN ('start', 'pause', 'resume', 'start_rest', 'end_rest', "
            "'completed', 'abandoned')",
            name="ck_focus_event_action",
        ),
        sa.CheckConstraint(
            "phase_after IN ('work', 'paused_work', 'rest', 'paused_rest', 'ended')",
            name="ck_focus_event_phase",
        ),
    )


def downgrade() -> None:
    op.drop_table("focus_events")
    op.drop_constraint("ck_focus_single_source", "focus_sessions", type_="check")
    for constraint, column in (
        ("fk_focus_owned_task", "goal_task_id"),
        ("fk_focus_owned_agenda", "agenda_item_id"),
    ):
        op.drop_constraint(constraint, "focus_sessions", type_="foreignkey")
        op.drop_column("focus_sessions", column)
    op.drop_constraint("ck_focus_timing_version", "focus_sessions", type_="check")
    op.drop_column("focus_sessions", "timing_version")
    op.drop_constraint("uq_focus_id_profile", "focus_sessions", type_="unique")
    op.drop_constraint("uq_agenda_id_profile", "agenda_items", type_="unique")
