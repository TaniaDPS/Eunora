"""Private erasure restrictions and unlinkable deletion recovery."""

import sqlalchemy as sa

from alembic import op

revision = "20261112_0022"
down_revision = "20261112_0021"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.add_column("deletion_receipts", sa.Column("recovery_key_hash", sa.String(64)))
    op.create_index(
        "ix_deletion_receipts_recovery_key_hash",
        "deletion_receipts",
        ["recovery_key_hash"],
        unique=True,
    )
    op.add_column("deletion_receipts", sa.Column("subject_digest", sa.String(64)))
    op.create_index(
        "ix_deletion_receipts_subject_digest", "deletion_receipts", ["subject_digest"], unique=True
    )


def downgrade() -> None:
    op.drop_index("ix_deletion_receipts_subject_digest", table_name="deletion_receipts")
    op.drop_column("deletion_receipts", "subject_digest")
    op.drop_index("ix_deletion_receipts_recovery_key_hash", table_name="deletion_receipts")
    op.drop_column("deletion_receipts", "recovery_key_hash")
