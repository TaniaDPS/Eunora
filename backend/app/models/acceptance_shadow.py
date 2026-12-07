from datetime import datetime
from typing import Any
from uuid import UUID

from sqlalchemy import JSON, CheckConstraint, DateTime, Float, ForeignKeyConstraint, String, Uuid
from sqlalchemy.orm import Mapped, mapped_column

from app.db.base import Base


class AcceptanceShadow(Base):
    __tablename__ = "acceptance_shadow"
    __table_args__ = (
        ForeignKeyConstraint(
            ("intervention_id", "profile_id"),
            ("interventions.id", "interventions.profile_id"),
            ondelete="CASCADE",
        ),
        CheckConstraint(
            "(probability IS NULL AND model_version IS NULL AND predicted_at IS NULL) OR "
            "(probability IS NOT NULL AND probability BETWEEN 0 AND 1 AND "
            "model_version IS NOT NULL AND predicted_at >= captured_at "
            "AND predicted_at IS NOT NULL)",
            name="ck_acceptance_shadow_prediction",
        ),
    )

    intervention_id: Mapped[UUID] = mapped_column(Uuid, primary_key=True)
    profile_id: Mapped[UUID] = mapped_column(Uuid, index=True)
    context_type: Mapped[str] = mapped_column(String(20))
    evidence_version: Mapped[str] = mapped_column(String(50))
    feature_version: Mapped[str] = mapped_column(String(64))
    taxonomy_version: Mapped[str] = mapped_column(String(40))
    usage_notice_version: Mapped[str] = mapped_column(String(40))
    training_notice_version: Mapped[str] = mapped_column(String(40))
    captured_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))
    oldest_window_end: Mapped[datetime] = mapped_column(DateTime(timezone=True), index=True)
    evidence: Mapped[dict[str, Any]] = mapped_column(JSON)
    probability: Mapped[float | None] = mapped_column(Float)
    model_version: Mapped[str | None] = mapped_column(String(64))
    predicted_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
