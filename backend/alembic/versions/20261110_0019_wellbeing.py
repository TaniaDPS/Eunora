"""Voluntary numeric wellbeing history and independent consent."""

from collections.abc import Sequence

import sqlalchemy as sa

from alembic import op

revision: str = "20261110_0019"
down_revision: str | None = "20261110_0018"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    op.drop_constraint("ck_consent_type_controlled", "consent_events", type_="check")
    op.create_check_constraint(
        "ck_consent_type_controlled",
        "consent_events",
        "consent_type IN ('PRIVACY_NOTICE', 'USAGE_METRICS_PROCESSING', 'MODEL_TRAINING', "
        "'WELLBEING_HISTORY')",
    )
    op.create_table(
        "wellbeing_check_ins",
        sa.Column("id", sa.Uuid(), primary_key=True),
        sa.Column(
            "profile_id",
            sa.Uuid(),
            sa.ForeignKey("anonymous_profiles.id", ondelete="CASCADE"),
            primary_key=True,
        ),
        sa.Column("recorded_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("time_zone", sa.String(100), nullable=False),
        sa.Column("mood", sa.Integer(), nullable=False),
        sa.Column("energy", sa.Integer(), nullable=False),
        sa.CheckConstraint("mood BETWEEN 1 AND 5", name="ck_wellbeing_mood"),
        sa.CheckConstraint("energy BETWEEN 1 AND 5", name="ck_wellbeing_energy"),
    )
    op.create_index(
        "ix_wellbeing_profile_recorded", "wellbeing_check_ins", ["profile_id", "recorded_at", "id"]
    )
    op.create_index("ix_wellbeing_recorded", "wellbeing_check_ins", ["recorded_at"])


def downgrade() -> None:
    op.drop_table("wellbeing_check_ins")
    # Only the purpose introduced by this revision is removed; older events survive.
    op.execute("DELETE FROM consent_events WHERE consent_type = 'WELLBEING_HISTORY'")
    op.drop_constraint("ck_consent_type_controlled", "consent_events", type_="check")
    op.create_check_constraint(
        "ck_consent_type_controlled",
        "consent_events",
        "consent_type IN ('PRIVACY_NOTICE', 'USAGE_METRICS_PROCESSING', 'MODEL_TRAINING')",
    )
