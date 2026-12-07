"""Store opt-in evidence and one shadow prediction per intervention."""

import sqlalchemy as sa

from alembic import op

revision = "20261207_0029"
down_revision = "20261207_0028"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.create_unique_constraint("uq_intervention_id_profile", "interventions", ["id", "profile_id"])
    op.create_table(
        "acceptance_shadow",
        sa.Column("intervention_id", sa.Uuid(), primary_key=True),
        sa.Column("profile_id", sa.Uuid(), nullable=False),
        sa.Column("context_type", sa.String(20), nullable=False),
        sa.Column("evidence_version", sa.String(50), nullable=False),
        sa.Column("feature_version", sa.String(64), nullable=False),
        sa.Column("taxonomy_version", sa.String(40), nullable=False),
        sa.Column("usage_notice_version", sa.String(40), nullable=False),
        sa.Column("training_notice_version", sa.String(40), nullable=False),
        sa.Column("captured_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("oldest_window_end", sa.DateTime(timezone=True), nullable=False),
        sa.Column("evidence", sa.JSON(), nullable=False),
        sa.Column("probability", sa.Float()),
        sa.Column("model_version", sa.String(64)),
        sa.Column("predicted_at", sa.DateTime(timezone=True)),
        sa.ForeignKeyConstraint(
            ["intervention_id", "profile_id"],
            ["interventions.id", "interventions.profile_id"],
            ondelete="CASCADE",
        ),
        sa.CheckConstraint(
            "(probability IS NULL AND model_version IS NULL AND predicted_at IS NULL) OR "
            "(probability IS NOT NULL AND probability BETWEEN 0 AND 1 AND "
            "model_version IS NOT NULL AND predicted_at >= captured_at "
            "AND predicted_at IS NOT NULL)",
            name="ck_acceptance_shadow_prediction",
        ),
    )
    op.create_index("ix_acceptance_shadow_profile_id", "acceptance_shadow", ["profile_id"])
    op.create_index(
        "ix_acceptance_shadow_oldest_window_end", "acceptance_shadow", ["oldest_window_end"]
    )


def downgrade() -> None:
    op.drop_table("acceptance_shadow")
    op.drop_constraint("uq_intervention_id_profile", "interventions", type_="unique")
