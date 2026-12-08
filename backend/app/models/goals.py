from __future__ import annotations

from datetime import date, datetime
from typing import TYPE_CHECKING
from uuid import UUID, uuid4

from sqlalchemy import (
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
    UniqueConstraint,
    Uuid,
)
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.db.base import Base, TimestampMixin
from app.domain.habits import HabitLabelKind
from app.domain.synced_content import TimeframeMode, TimeframeValue, cleared_content_fields

if TYPE_CHECKING:
    from app.models.entities import AnonymousProfile


class Goal(TimestampMixin, Base):
    __tablename__ = "goals"
    __table_args__ = (
        UniqueConstraint("profile_id", "client_goal_id", name="uq_goal_profile_client"),
        UniqueConstraint("id", "profile_id", name="uq_goal_id_profile"),
        CheckConstraint(
            "(label_kind = 'preset' AND label_key IS NOT NULL "
            "AND length(label_key) BETWEEN 1 AND 64) OR "
            "(label_kind = 'custom_local' AND label_key IS NULL)",
            name="ck_goal_label",
        ),
        CheckConstraint(
            "(timeframe_mode IS NULL AND timeframe_date IS NULL) OR "
            "(timeframe_mode IS NOT NULL AND ((timeframe_mode = 'date' AND "
            "timeframe_date IS NOT NULL) OR (timeframe_mode IN "
            "('thisWeek', 'thisMonth', 'noDate', 'continuous') AND timeframe_date IS NULL)))",
            name="ck_goal_timeframe",
        ),
        Index(
            "ix_goals_profile_state_created",
            "profile_id",
            "archived_at",
            "completed_at",
            "created_at",
        ),
    )

    id: Mapped[UUID] = mapped_column(Uuid, primary_key=True, default=uuid4)
    client_goal_id: Mapped[UUID] = mapped_column(Uuid, nullable=False)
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
            name="goal_label_kind",
            length=20,
        ),
        nullable=False,
    )
    label_key: Mapped[str | None] = mapped_column(String(64))
    title: Mapped[str | None] = mapped_column(String(200))
    category: Mapped[str | None] = mapped_column(String(16))
    timeframe_mode: Mapped[TimeframeMode | None] = mapped_column(String(16))
    timeframe_date: Mapped[date | None] = mapped_column(Date)
    cleared_content_mask: Mapped[int | None] = mapped_column(SmallInteger)
    completed_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    archived_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))

    profile: Mapped[AnonymousProfile] = relationship(back_populates="goals")
    tasks: Mapped[list[GoalTask]] = relationship(
        back_populates="goal", cascade="all, delete-orphan", passive_deletes=True
    )

    @property
    def timeframe(self) -> TimeframeValue | None:
        if self.timeframe_mode is None:
            return None
        return {"mode": self.timeframe_mode, "date": self.timeframe_date}

    @timeframe.setter
    def timeframe(self, value: TimeframeValue | None) -> None:
        self.timeframe_mode = value["mode"] if value is not None else None
        self.timeframe_date = value.get("date") if value is not None else None

    @property
    def cleared_content_fields(self) -> list[str]:
        return cleared_content_fields(self.cleared_content_mask)


class GoalTask(TimestampMixin, Base):
    __tablename__ = "goal_tasks"
    __table_args__ = (
        ForeignKeyConstraint(
            ["goal_id", "profile_id"],
            ["goals.id", "goals.profile_id"],
            ondelete="CASCADE",
            name="fk_task_owned_goal",
        ),
        UniqueConstraint("profile_id", "client_task_id", name="uq_task_profile_client"),
        UniqueConstraint("id", "profile_id", name="uq_task_id_profile"),
        CheckConstraint("position BETWEEN 0 AND 2147483647", name="ck_task_position"),
        CheckConstraint(
            "(label_kind = 'preset' AND label_key IS NOT NULL "
            "AND length(label_key) BETWEEN 1 AND 64) OR "
            "(label_kind = 'custom_local' AND label_key IS NULL)",
            name="ck_task_label",
        ),
        Index(
            "ix_tasks_profile_goal_order",
            "profile_id",
            "goal_id",
            "archived_at",
            "position",
            "created_at",
            "id",
        ),
    )

    id: Mapped[UUID] = mapped_column(Uuid, primary_key=True, default=uuid4)
    client_task_id: Mapped[UUID] = mapped_column(Uuid, nullable=False)
    profile_id: Mapped[UUID] = mapped_column(
        ForeignKey("anonymous_profiles.id", ondelete="CASCADE"), nullable=False
    )
    goal_id: Mapped[UUID] = mapped_column(Uuid, nullable=False)
    creation_fingerprint: Mapped[str] = mapped_column(String(64), nullable=False)
    label_kind: Mapped[HabitLabelKind] = mapped_column(
        Enum(
            HabitLabelKind,
            values_callable=lambda e: [v.value for v in e],
            native_enum=False,
            create_constraint=True,
            name="task_label_kind",
            length=20,
        ),
        nullable=False,
    )
    label_key: Mapped[str | None] = mapped_column(String(64))
    title: Mapped[str | None] = mapped_column(String(200))
    position: Mapped[int] = mapped_column(Integer, nullable=False, default=0)
    completed_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    archived_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    goal: Mapped[Goal] = relationship(back_populates="tasks")
