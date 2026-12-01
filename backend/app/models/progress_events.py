from datetime import datetime
from uuid import UUID, uuid4

from sqlalchemy import Boolean, DateTime, ForeignKey, ForeignKeyConstraint, Index, Uuid
from sqlalchemy.orm import Mapped, mapped_column

from app.db.base import Base, utc_now


class ProgressEvent(Base):
    __tablename__ = "progress_events"
    __table_args__ = (
        ForeignKeyConstraint(
            ["goal_id", "profile_id"], ["goals.id", "goals.profile_id"], ondelete="CASCADE"
        ),
        ForeignKeyConstraint(
            ["task_id", "profile_id"],
            ["goal_tasks.id", "goal_tasks.profile_id"],
            ondelete="CASCADE",
        ),
        Index("ix_progress_profile_occurred", "profile_id", "occurred_at"),
    )
    id: Mapped[UUID] = mapped_column(Uuid, primary_key=True, default=uuid4)
    profile_id: Mapped[UUID] = mapped_column(
        ForeignKey("anonymous_profiles.id", ondelete="CASCADE"), nullable=False
    )
    goal_id: Mapped[UUID] = mapped_column(Uuid, nullable=False)
    task_id: Mapped[UUID | None] = mapped_column(Uuid)
    is_completed: Mapped[bool] = mapped_column(Boolean, nullable=False)
    occurred_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=utc_now, nullable=False
    )
