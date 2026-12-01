"""Message moments, activation and owner-safe personal references.

Revision ID: 20261102_0014
Revises: 20261102_0013
"""

from collections.abc import Sequence

import sqlalchemy as sa

from alembic import op

revision: str = "20261102_0014"
down_revision: str | None = "20261102_0013"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    # Never silently shorten existing personal text when adopting Flutter's limit.
    if op.get_bind().scalar(
        sa.text("SELECT EXISTS (SELECT 1 FROM personal_messages WHERE length(content) > 120)")
    ):
        raise RuntimeError(
            "Personal messages exceed 120 characters; revise them explicitly before upgrading"
        )
    op.drop_constraint("ck_personal_message_content", "personal_messages", type_="check")
    op.alter_column(
        "personal_messages", "content", existing_type=sa.String(2000), type_=sa.String(120)
    )
    op.create_check_constraint(
        "ck_personal_message_content", "personal_messages", "length(content) BETWEEN 1 AND 120"
    )
    # Legacy rows receive the minimal intervention moment; new requests choose moments explicitly.
    op.add_column(
        "personal_messages",
        sa.Column("triggers_mask", sa.Integer(), nullable=False, server_default=sa.text("4")),
    )
    op.add_column(
        "personal_messages",
        sa.Column("active", sa.Boolean(), nullable=False, server_default=sa.true()),
    )
    op.alter_column("personal_messages", "triggers_mask", server_default=None)
    op.create_check_constraint(
        "ck_personal_message_triggers", "personal_messages", "triggers_mask BETWEEN 1 AND 7"
    )
    op.create_unique_constraint("uq_guiding_id_profile", "guiding_intentions", ["id", "profile_id"])
    for column, table, constraint in (
        ("intention_id", "guiding_intentions", "fk_personal_message_owned_intention"),
        ("goal_id", "goals", "fk_personal_message_owned_goal"),
    ):
        op.add_column("personal_messages", sa.Column(column, sa.Uuid(), nullable=True))
        op.create_foreign_key(
            constraint,
            "personal_messages",
            table,
            [column, "profile_id"],
            ["id", "profile_id"],
            ondelete="NO ACTION",
        )
        name = "intention" if column == "intention_id" else "goal"
        op.create_index(
            f"ix_personal_messages_profile_{name}", "personal_messages", ["profile_id", column]
        )


def downgrade() -> None:
    for name in ("intention", "goal"):
        op.drop_index(f"ix_personal_messages_profile_{name}", table_name="personal_messages")
        op.drop_constraint(
            f"fk_personal_message_owned_{name}", "personal_messages", type_="foreignkey"
        )
        op.drop_column("personal_messages", f"{name}_id")
    op.drop_constraint("uq_guiding_id_profile", "guiding_intentions", type_="unique")
    op.drop_constraint("ck_personal_message_triggers", "personal_messages", type_="check")
    op.drop_column("personal_messages", "triggers_mask")
    op.drop_column("personal_messages", "active")
    op.drop_constraint("ck_personal_message_content", "personal_messages", type_="check")
    op.alter_column(
        "personal_messages", "content", existing_type=sa.String(120), type_=sa.String(2000)
    )
    op.create_check_constraint(
        "ck_personal_message_content", "personal_messages", "length(content) BETWEEN 1 AND 2000"
    )
