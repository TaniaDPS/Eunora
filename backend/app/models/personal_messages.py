from uuid import UUID, uuid4

from sqlalchemy import (
    Boolean,
    CheckConstraint,
    ForeignKey,
    ForeignKeyConstraint,
    Index,
    Integer,
    String,
    UniqueConstraint,
    Uuid,
    true,
)
from sqlalchemy.orm import Mapped, mapped_column

from app.db.base import Base, TimestampMixin
from app.domain.personal_messages import TRIGGER_BITS, MessageTrigger


class PersonalMessage(TimestampMixin, Base):
    __tablename__ = "personal_messages"
    __table_args__ = (
        UniqueConstraint("profile_id", "client_message_id", name="uq_message_profile_client"),
        CheckConstraint("length(content) BETWEEN 1 AND 120", name="ck_personal_message_content"),
        CheckConstraint("triggers_mask BETWEEN 1 AND 7", name="ck_personal_message_triggers"),
        ForeignKeyConstraint(
            ["goal_id", "profile_id"],
            ["goals.id", "goals.profile_id"],
            name="fk_personal_message_owned_goal",
            ondelete="NO ACTION",
        ),
        ForeignKeyConstraint(
            ["intention_id", "profile_id"],
            ["guiding_intentions.id", "guiding_intentions.profile_id"],
            name="fk_personal_message_owned_intention",
            ondelete="NO ACTION",
        ),
        Index("ix_personal_messages_profile_created", "profile_id", "created_at", "id"),
        Index("ix_personal_messages_profile_goal", "profile_id", "goal_id"),
        Index("ix_personal_messages_profile_intention", "profile_id", "intention_id"),
    )

    id: Mapped[UUID] = mapped_column(Uuid, primary_key=True, default=uuid4)
    client_message_id: Mapped[UUID | None] = mapped_column(Uuid)
    profile_id: Mapped[UUID] = mapped_column(
        ForeignKey("anonymous_profiles.id", ondelete="CASCADE"), nullable=False
    )
    content: Mapped[str] = mapped_column(String(120), nullable=False)
    triggers_mask: Mapped[int] = mapped_column(Integer, nullable=False)
    active: Mapped[bool] = mapped_column(
        Boolean, nullable=False, default=True, server_default=true()
    )
    goal_id: Mapped[UUID | None] = mapped_column(Uuid)
    intention_id: Mapped[UUID | None] = mapped_column(Uuid)

    @property
    def triggers(self) -> list[MessageTrigger]:
        return [trigger for trigger, bit in TRIGGER_BITS.items() if self.triggers_mask & bit]

    @triggers.setter
    def triggers(self, values: list[MessageTrigger]) -> None:
        self.triggers_mask = sum(TRIGGER_BITS[value] for value in values)


class MessageCreationReceipt(Base):
    """Keep replay identity after physical deletion, without retaining message text."""

    __tablename__ = "message_creation_receipts"
    profile_id: Mapped[UUID] = mapped_column(
        ForeignKey("anonymous_profiles.id", ondelete="CASCADE"), primary_key=True
    )
    client_message_id: Mapped[UUID] = mapped_column(Uuid, primary_key=True)
    message_id: Mapped[UUID] = mapped_column(Uuid, nullable=False)
    fingerprint: Mapped[str] = mapped_column(String(64), nullable=False)
