from datetime import datetime
from uuid import UUID

from sqlalchemy import JSON, CheckConstraint, DateTime, ForeignKey, Index, Integer, String, Uuid
from sqlalchemy.orm import Mapped, mapped_column

from app.db.base import Base


class ExerciseExecution(Base):
    __tablename__ = "exercise_executions"
    __table_args__ = (
        CheckConstraint(
            "status IN ('active', 'completed', 'abandoned')", name="ck_execution_status"
        ),
        CheckConstraint(
            "(status = 'active' AND ended_at IS NULL AND client_finish_id IS NULL "
            "AND effective_seconds IS NULL AND result IS NULL) OR "
            "(status <> 'active' AND ended_at IS NOT NULL AND ended_at >= started_at "
            "AND client_finish_id IS NOT NULL "
            "AND ((status = 'abandoned' AND effective_seconds IS NULL) OR "
            "(effective_seconds IS NOT NULL AND effective_seconds BETWEEN 0 AND 86400)))",
            name="ck_execution_finish",
        ),
        Index("ix_executions_profile_started", "profile_id", "started_at", "id"),
    )

    # The client UUID is scoped to its profile, also for lost-start reconciliation.
    id: Mapped[UUID] = mapped_column(Uuid, primary_key=True)
    profile_id: Mapped[UUID] = mapped_column(
        ForeignKey("anonymous_profiles.id", ondelete="CASCADE"), primary_key=True
    )
    exercise_id: Mapped[str] = mapped_column(String(30), nullable=False)
    started_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False)
    status: Mapped[str] = mapped_column(String(15), nullable=False, default="active")
    intervention_id: Mapped[UUID | None] = mapped_column(
        ForeignKey("interventions.id", ondelete="SET NULL")
    )
    focus_session_id: Mapped[UUID | None] = mapped_column(
        ForeignKey("focus_sessions.id", ondelete="SET NULL")
    )
    client_finish_id: Mapped[UUID | None] = mapped_column(Uuid)
    ended_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    effective_seconds: Mapped[int | None] = mapped_column(Integer)
    result: Mapped[dict[str, int] | None] = mapped_column(JSON(none_as_null=True))
