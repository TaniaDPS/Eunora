"""Make focus starts idempotent and allow one active session per profile.

Revision ID: 20261024_0005
Revises: 20261006_0004
"""

from collections.abc import Sequence

import sqlalchemy as sa

from alembic import op

revision: str = "20261024_0005"
down_revision: str | None = "20261006_0004"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    if op.get_context().as_sql:
        raise RuntimeError("Focus migration requires live PostgreSQL validation")

    connection = op.get_bind()

    # Impedir escrituras concurrentes durante la validación.
    connection.execute(sa.text("LOCK TABLE focus_sessions IN ACCESS EXCLUSIVE MODE"))

    duplicate_profile = connection.scalar(
        sa.text(
            "SELECT profile_id FROM focus_sessions "
            "WHERE outcome = 'ACTIVE' "
            "GROUP BY profile_id HAVING count(*) > 1 LIMIT 1"
        )
    )
    if duplicate_profile is not None:
        raise RuntimeError(
            "Migration stopped: a profile has multiple active "
            "focus sessions. Resolve these records before upgrading."
        )

    op.add_column(
        "focus_sessions",
        sa.Column(
            "client_focus_id",
            sa.Uuid(),
            server_default=sa.text("gen_random_uuid()"),
            nullable=False,
        ),
    )
    op.alter_column(
        "focus_sessions",
        "client_focus_id",
        server_default=None,
    )

    op.create_unique_constraint(
        "uq_focus_profile_client_focus_id",
        "focus_sessions",
        ["profile_id", "client_focus_id"],
    )

    op.create_index(
        "uq_focus_profile_active",
        "focus_sessions",
        ["profile_id"],
        unique=True,
        postgresql_where=sa.text("outcome = 'ACTIVE'"),
    )


def downgrade() -> None:
    op.drop_index(
        "uq_focus_profile_active",
        table_name="focus_sessions",
    )
    op.drop_constraint(
        "uq_focus_profile_client_focus_id",
        "focus_sessions",
        type_="unique",
    )
    op.drop_column(
        "focus_sessions",
        "client_focus_id",
    )
