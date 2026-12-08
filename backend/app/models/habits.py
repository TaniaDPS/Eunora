from __future__ import annotations

from datetime import date, datetime, time
from typing import TYPE_CHECKING
from uuid import UUID, uuid4

from sqlalchemy import (
    Boolean,
    CheckConstraint,
    Date,
    DateTime,
    Enum,
    ForeignKey,
    ForeignKeyConstraint,
    Index,
    Integer,
    SmallInteger,
    String,
    Time,
    UniqueConstraint,
    Uuid,
)
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.db.base import Base, TimestampMixin, utc_now
from app.domain.habits import HabitFrequency, HabitLabelKind
from app.domain.synced_content import cleared_content_fields

if TYPE_CHECKING:
    from app.models.entities import AnonymousProfile


class Habit(TimestampMixin, Base):
    __tablename__ = "habits"
    __table_args__ = (
        ForeignKeyConstraint(
            ["goal_id", "profile_id"],
            ["goals.id", "goals.profile_id"],
            ondelete="NO ACTION",
            name="fk_habit_owned_goal",
        ),
        Index("ix_habits_profile_goal", "profile_id", "goal_id"),
        UniqueConstraint("profile_id", "client_habit_id", name="uq_habit_profile_client"),
        UniqueConstraint("id", "profile_id", name="uq_habit_id_profile"),
        Index(
            "ix_habits_profile_state_created",
            "profile_id",
            "archived_at",
            "is_active",
            "created_at",
        ),
        CheckConstraint(
            "(label_kind = 'preset' AND label_key IS NOT NULL "
            "AND length(label_key) BETWEEN 1 AND 64) "
            "OR (label_kind = 'custom_local' AND label_key IS NULL)",
            name="ck_habit_label",
        ),
        CheckConstraint(
            "(frequency_type = 'daily' AND weekdays_mask = 0 AND times_per_week IS NULL) OR "
            "(frequency_type = 'specific_days' AND weekdays_mask BETWEEN 1 AND 127 "
            "AND times_per_week IS NULL) OR (frequency_type = 'times_per_week' "
            "AND weekdays_mask = 0 AND times_per_week BETWEEN 1 AND 7 "
            "AND times_per_week IS NOT NULL)",
            name="ck_habit_frequency",
        ),
        CheckConstraint("archived_at IS NULL OR NOT is_active", name="ck_habit_archived_inactive"),
    )

    id: Mapped[UUID] = mapped_column(Uuid, primary_key=True, default=uuid4)
    client_habit_id: Mapped[UUID] = mapped_column(Uuid, nullable=False)
    goal_id: Mapped[UUID | None] = mapped_column(Uuid)
    profile_id: Mapped[UUID] = mapped_column(
        ForeignKey("anonymous_profiles.id", ondelete="CASCADE"), index=True, nullable=False
    )
    creation_fingerprint: Mapped[str] = mapped_column(String(64), nullable=False)
    label_kind: Mapped[HabitLabelKind] = mapped_column(
        Enum(
            HabitLabelKind,
            values_callable=lambda e: [v.value for v in e],
            native_enum=False,
            create_constraint=True,
            name="habit_label_kind",
            length=20,
        ),
        nullable=False,
    )
    label_key: Mapped[str | None] = mapped_column(String(64))
    title: Mapped[str | None] = mapped_column(String(200))
    category: Mapped[str | None] = mapped_column(String(16))
    cleared_content_mask: Mapped[int | None] = mapped_column(SmallInteger)
    frequency_type: Mapped[HabitFrequency] = mapped_column(
        Enum(
            HabitFrequency,
            values_callable=lambda e: [v.value for v in e],
            native_enum=False,
            create_constraint=True,
            name="habit_frequency_type",
            length=20,
        ),
        nullable=False,
    )
    weekdays_mask: Mapped[int] = mapped_column(Integer, nullable=False, default=0)
    times_per_week: Mapped[int | None] = mapped_column(Integer)
    scheduled_time: Mapped[time | None] = mapped_column(Time(timezone=False))
    time_zone: Mapped[str] = mapped_column(String(64), nullable=False)
    is_active: Mapped[bool] = mapped_column(Boolean, nullable=False, default=True)
    archived_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))

    @property
    def cleared_content_fields(self) -> list[str]:
        return cleared_content_fields(self.cleared_content_mask)

    profile: Mapped[AnonymousProfile] = relationship(back_populates="habits")
    completions: Mapped[list[HabitCompletion]] = relationship(
        back_populates="habit", cascade="all, delete-orphan", passive_deletes=True
    )

    @property
    def days_of_week(self) -> list[int] | None:
        if self.frequency_type != HabitFrequency.SPECIFIC_DAYS:
            return None
        return [day for day in range(1, 8) if self.weekdays_mask & (1 << (day - 1))]

    @property
    def target_this_week(self) -> int:
        if self.frequency_type == HabitFrequency.DAILY:
            return 7
        if self.frequency_type == HabitFrequency.SPECIFIC_DAYS:
            return self.weekdays_mask.bit_count()
        return self.times_per_week or 0


class HabitCompletion(Base):
    __tablename__ = "habit_completions"
    __table_args__ = (
        ForeignKeyConstraint(
            ["habit_id", "profile_id"],
            ["habits.id", "habits.profile_id"],
            ondelete="CASCADE",
            name="fk_completion_owned_habit",
        ),
        UniqueConstraint("habit_id", "completed_on", name="uq_completion_habit_date"),
        UniqueConstraint("profile_id", "client_completion_id", name="uq_completion_profile_client"),
        Index("ix_completions_profile_date", "profile_id", "completed_on"),
        Index("ix_completions_habit_date", "habit_id", "completed_on"),
    )

    id: Mapped[UUID] = mapped_column(Uuid, primary_key=True, default=uuid4)
    client_completion_id: Mapped[UUID] = mapped_column(Uuid, nullable=False)
    profile_id: Mapped[UUID] = mapped_column(
        ForeignKey("anonymous_profiles.id", ondelete="CASCADE"), nullable=False
    )
    habit_id: Mapped[UUID] = mapped_column(Uuid, nullable=False)
    completed_on: Mapped[date] = mapped_column(Date, nullable=False)
    recorded_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=utc_now, nullable=False
    )
    habit: Mapped[Habit] = relationship(back_populates="completions")
