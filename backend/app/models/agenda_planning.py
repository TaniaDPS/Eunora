from datetime import datetime
from uuid import UUID, uuid4

from sqlalchemy import JSON, DateTime, ForeignKey, Index, String, UniqueConstraint, Uuid, func
from sqlalchemy.orm import Mapped, mapped_column

from app.db.base import Base, utc_now


class AgendaReplanApplication(Base):
    """Durable idempotency receipt; previews never create rows."""

    __tablename__ = "agenda_replan_applications"
    __table_args__ = (
        UniqueConstraint("profile_id", "client_application_id", name="uq_replan_profile_client"),
        Index("ix_replan_profile_applied", "profile_id", "applied_at"),
    )

    id: Mapped[UUID] = mapped_column(Uuid, primary_key=True, default=uuid4)
    client_application_id: Mapped[UUID] = mapped_column(Uuid, nullable=False)
    profile_id: Mapped[UUID] = mapped_column(
        ForeignKey("anonymous_profiles.id", ondelete="CASCADE"), nullable=False
    )
    creation_fingerprint: Mapped[str] = mapped_column(String(64), nullable=False)
    changes: Mapped[list[dict[str, str]]] = mapped_column(JSON, nullable=False)
    applied_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=utc_now, server_default=func.now(), nullable=False
    )
