"""Add idempotency identifier to intervention response events.

Revision ID: 20261006_0004
Revises: 20261003_0003
Create Date: 2026-10-06
"""

from collections.abc import Sequence

import sqlalchemy as sa

from alembic import op

revision: str = "20261006_0004"
down_revision: str | None = "20261003_0003"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    op.add_column(
        "intervention_response_events",
        sa.Column(
            "client_response_id",
            sa.Uuid(),
            server_default=sa.text("gen_random_uuid()"),
            nullable=False,
        ),
    )
    op.alter_column(
        "intervention_response_events",
        "client_response_id",
        server_default=None,
    )
    op.create_unique_constraint(
        "uq_response_profile_client_response_id",
        "intervention_response_events",
        ["profile_id", "client_response_id"],
    )


def downgrade() -> None:
    op.drop_constraint(
        "uq_response_profile_client_response_id",
        "intervention_response_events",
        type_="unique",
    )
    op.drop_column(
        "intervention_response_events",
        "client_response_id",
    )
