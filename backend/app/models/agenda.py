from __future__ import annotations

from datetime import date, datetime, time
from uuid import UUID, uuid4

from sqlalchemy import (
    CheckConstraint,
    Date,
    DateTime,
    ForeignKey,
    ForeignKeyConstraint,
    Index,
    Integer,
    SmallInteger,
    String,
    Time,
    UniqueConstraint,
    Uuid,
    text,
)
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.db.base import Base, TimestampMixin
from app.domain.synced_content import cleared_content_fields
from app.models.goals import GoalTask


class AgendaItem(TimestampMixin, Base):
    __tablename__ = "agenda_items"
    __table_args__ = (
        UniqueConstraint("id", "profile_id", name="uq_agenda_id_profile"),
        ForeignKeyConstraint(
            ["goal_task_id", "profile_id"],
            ["goal_tasks.id", "goal_tasks.profile_id"],
            name="fk_agenda_owned_task",
            ondelete="CASCADE",
        ),
        ForeignKeyConstraint(
            ["goal_id", "profile_id"],
            ["goals.id", "goals.profile_id"],
            name="fk_agenda_owned_goal",
            ondelete="NO ACTION",
        ),
        UniqueConstraint("profile_id", "client_agenda_item_id", name="uq_agenda_profile_client"),
        CheckConstraint(
            "(source_kind = 'goal_task' AND goal_task_id IS NOT NULL "
            "AND label_kind IS NULL AND label_key IS NULL AND completed_at IS NULL) OR "
            "(source_kind = 'personal_activity' AND goal_task_id IS NULL "
            "AND label_kind IS NOT NULL AND ((label_kind = 'preset' AND label_key IS NOT NULL "
            "AND length(label_key) BETWEEN 1 AND 64) OR "
            "(label_kind = 'custom_local' AND label_key IS NULL)))",
            name="ck_agenda_source",
        ),
        CheckConstraint(
            "(start_time IS NULL AND end_time IS NULL) OR "
            "(start_time IS NOT NULL AND end_time IS NOT NULL AND end_time > start_time)",
            name="ck_agenda_interval",
        ),
        CheckConstraint("position BETWEEN 0 AND 2147483647", name="ck_agenda_position"),
        CheckConstraint(
            "source_kind = 'personal_activity' OR "
            "(title IS NULL AND category IS NULL AND goal_id IS NULL)",
            name="ck_agenda_personal_content",
        ),
        CheckConstraint(
            "estimated_duration_minutes BETWEEN 1 AND 1439", name="ck_agenda_duration_estimate"
        ),
        Index(
            "uq_agenda_active_task",
            "goal_task_id",
            unique=True,
            postgresql_where=text("archived_at IS NULL AND goal_task_id IS NOT NULL"),
            sqlite_where=text("archived_at IS NULL AND goal_task_id IS NOT NULL"),
        ),
        Index(
            "ix_agenda_profile_date_time",
            "profile_id",
            "scheduled_date",
            "archived_at",
            "start_time",
            "position",
            "id",
        ),
        Index("ix_agenda_profile_state", "profile_id", "archived_at", "completed_at"),
    )

    id: Mapped[UUID] = mapped_column(Uuid, primary_key=True, default=uuid4)
    client_agenda_item_id: Mapped[UUID] = mapped_column(Uuid, nullable=False)
    profile_id: Mapped[UUID] = mapped_column(
        ForeignKey("anonymous_profiles.id", ondelete="CASCADE"), nullable=False
    )
    source_kind: Mapped[str] = mapped_column(String(20), nullable=False)
    goal_task_id: Mapped[UUID | None] = mapped_column(Uuid)
    label_kind: Mapped[str | None] = mapped_column(String(20))
    label_key: Mapped[str | None] = mapped_column(String(64))
    title: Mapped[str | None] = mapped_column(String(200))
    category: Mapped[str | None] = mapped_column(String(16))
    goal_id: Mapped[UUID | None] = mapped_column(Uuid)
    estimated_duration_minutes: Mapped[int | None] = mapped_column(SmallInteger)
    cleared_content_mask: Mapped[int | None] = mapped_column(SmallInteger)
    scheduled_date: Mapped[date] = mapped_column(Date, nullable=False)
    start_time: Mapped[time | None] = mapped_column(Time(timezone=False))
    end_time: Mapped[time | None] = mapped_column(Time(timezone=False))
    time_zone: Mapped[str] = mapped_column(String(64), nullable=False)
    position: Mapped[int] = mapped_column(Integer, nullable=False, default=0)
    completed_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    archived_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    creation_fingerprint: Mapped[str] = mapped_column(String(64), nullable=False)
    # View-only: writes use the owned task explicitly under the common profile lock.
    task: Mapped[GoalTask | None] = relationship(viewonly=True, lazy="raise")

    @property
    def cleared_content_fields(self) -> list[str]:
        return cleared_content_fields(self.cleared_content_mask)
