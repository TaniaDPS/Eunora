"""Opt-in per-owner general rules; existing users remain unconfigured."""

import sqlalchemy as sa

from alembic import op

revision = "20261206_0027"
down_revision = "20261203_0026"
branch_labels = None
depends_on = None


def upgrade() -> None:
    for column in (
        sa.Column("recreational_daily_limit_seconds", sa.Integer(), nullable=True),
        sa.Column("rest_start", sa.Time(timezone=False), nullable=True),
        sa.Column("rest_end", sa.Time(timezone=False), nullable=True),
        sa.Column("rest_minimum_usage_seconds", sa.Integer(), nullable=True),
        sa.Column("general_rules_valid_from", sa.DateTime(timezone=True), nullable=True),
    ):
        op.add_column("intervention_preferences", column)
    op.create_check_constraint(
        "ck_preference_recreational_limit",
        "intervention_preferences",
        "recreational_daily_limit_seconds IS NULL OR "
        "recreational_daily_limit_seconds BETWEEN 1 AND 86400",
    )
    op.create_check_constraint(
        "ck_preference_rest_configuration",
        "intervention_preferences",
        "(rest_start IS NULL AND rest_end IS NULL AND rest_minimum_usage_seconds IS NULL) OR "
        "(rest_start IS NOT NULL AND rest_end IS NOT NULL AND rest_start <> rest_end AND "
        "rest_minimum_usage_seconds IS NOT NULL AND "
        "rest_minimum_usage_seconds BETWEEN 1 AND 86400)",
    )


def downgrade() -> None:
    op.drop_constraint(
        "ck_preference_rest_configuration", "intervention_preferences", type_="check"
    )
    op.drop_constraint(
        "ck_preference_recreational_limit", "intervention_preferences", type_="check"
    )
    for name in (
        "general_rules_valid_from",
        "rest_minimum_usage_seconds",
        "rest_end",
        "rest_start",
        "recreational_daily_limit_seconds",
    ):
        op.drop_column("intervention_preferences", name)
