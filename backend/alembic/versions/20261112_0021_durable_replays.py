"""Optional client identities for message and consent creation replays."""

from collections.abc import Sequence

import sqlalchemy as sa

from alembic import op

revision: str = "20261112_0021"
down_revision: str | None = "20261110_0020"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    op.add_column("personal_messages", sa.Column("client_message_id", sa.Uuid(), nullable=True))
    op.create_table(
        "message_creation_receipts",
        sa.Column(
            "profile_id",
            sa.Uuid(),
            sa.ForeignKey("anonymous_profiles.id", ondelete="CASCADE"),
            primary_key=True,
        ),
        sa.Column("client_message_id", sa.Uuid(), primary_key=True),
        sa.Column("message_id", sa.Uuid(), nullable=False),
        sa.Column("fingerprint", sa.String(64), nullable=False),
    )
    op.create_unique_constraint(
        "uq_message_profile_client", "personal_messages", ["profile_id", "client_message_id"]
    )
    op.add_column("consent_events", sa.Column("client_event_id", sa.Uuid(), nullable=True))
    op.create_unique_constraint(
        "uq_consent_profile_client", "consent_events", ["profile_id", "client_event_id"]
    )


def downgrade() -> None:
    op.drop_constraint("uq_consent_profile_client", "consent_events", type_="unique")
    op.drop_column("consent_events", "client_event_id")
    op.drop_constraint("uq_message_profile_client", "personal_messages", type_="unique")
    op.drop_table("message_creation_receipts")
    op.drop_column("personal_messages", "client_message_id")
