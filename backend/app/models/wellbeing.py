from datetime import datetime
from uuid import UUID

from sqlalchemy import CheckConstraint, DateTime, ForeignKey, Index, Integer, String, Uuid
from sqlalchemy.orm import Mapped, mapped_column

from app.db.base import Base


class WellbeingCheckIn(Base):
    __tablename__ = "wellbeing_check_ins"
    __table_args__ = (
        CheckConstraint("mood BETWEEN 1 AND 5", name="ck_wellbeing_mood"),
        CheckConstraint("energy BETWEEN 1 AND 5", name="ck_wellbeing_energy"),
        Index("ix_wellbeing_profile_recorded", "profile_id", "recorded_at", "id"),
        Index("ix_wellbeing_recorded", "recorded_at"),
    )

    id: Mapped[UUID] = mapped_column(Uuid, primary_key=True)
    profile_id: Mapped[UUID] = mapped_column(
        ForeignKey("anonymous_profiles.id", ondelete="CASCADE"), primary_key=True
    )
    recorded_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False)
    time_zone: Mapped[str] = mapped_column(String(100), nullable=False)
    mood: Mapped[int] = mapped_column(Integer, nullable=False)
    energy: Mapped[int] = mapped_column(Integer, nullable=False)
