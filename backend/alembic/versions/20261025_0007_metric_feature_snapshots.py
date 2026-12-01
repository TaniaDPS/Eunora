"""Capture reproducible BE-S16 features without backfilling historical metrics.

Revision ID: 20261025_0007
Revises: 20261024_0006
"""

from collections.abc import Sequence

import sqlalchemy as sa

from alembic import op

revision: str = "20261025_0007"
down_revision: str | None = "20261024_0006"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    op.add_column("usage_metrics", sa.Column("feature_version", sa.String(50), nullable=True))
    op.add_column(
        "usage_metrics", sa.Column("feature_snapshot", sa.JSON(none_as_null=True), nullable=True)
    )
    op.add_column(
        "usage_metrics", sa.Column("feature_exclusion_reason", sa.String(40), nullable=True)
    )
    op.create_check_constraint(
        "ck_metric_feature_snapshot_state",
        "usage_metrics",
        "(feature_version IS NULL AND feature_snapshot IS NULL "
        "AND feature_exclusion_reason IS NULL) OR "
        "(feature_version IS NOT NULL AND length(feature_version) > 0 AND "
        "((feature_snapshot IS NOT NULL AND feature_exclusion_reason IS NULL) OR "
        "(feature_snapshot IS NULL AND feature_exclusion_reason IS NOT NULL "
        "AND feature_exclusion_reason IN "
        "('invalid_context', 'unsupported_taxonomy', 'invalid_features'))))",
    )


def downgrade() -> None:
    op.drop_constraint("ck_metric_feature_snapshot_state", "usage_metrics", type_="check")
    op.drop_column("usage_metrics", "feature_exclusion_reason")
    op.drop_column("usage_metrics", "feature_snapshot")
    op.drop_column("usage_metrics", "feature_version")
