"""Align stored historical presets with QA, without inferring intention provenance.

Only 6 and 4 change. Other custom numbers remain stored; application policy caps
their effective value at 4. No schema or unrelated preference/history is changed.
The conversion loses provenance (old 6 and custom 4 both become 4 or 2); an exact
inverse is impossible without a backup. Downgrade leaves converted data unchanged.
Reupgrade applies the mapping again, so a resulting 4 can become 2. See BE-10's
rollback policy before removing this revision from an existing database.
"""

import sqlalchemy as sa

from alembic import op

revision = "20261207_0028"
down_revision = "20261206_0027"
branch_labels = None
depends_on = None


def upgrade() -> None:
    # Freeze the historical mapping here; do not import mutable application policy.
    op.execute(
        sa.text(
            "UPDATE intervention_preferences SET max_per_24_hours = "
            "CASE max_per_24_hours WHEN 6 THEN 4 WHEN 4 THEN 2 END "
            "WHERE max_per_24_hours IN (6, 4)"
        )
    )


def downgrade() -> None:
    # No schema change and no truthful inverse. Never increase a user's limit.
    pass
