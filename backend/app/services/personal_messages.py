from uuid import UUID

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.errors import ConflictError, NotFoundError
from app.models import GuidingIntention, MessageCreationReceipt, PersonalMessage
from app.schemas.personal_messages import PersonalMessageCreate, PersonalMessagePatch
from app.services.goals import available_goal, fingerprint, validated_patch
from app.services.ownership import lock_owner


async def validate_intention(db: AsyncSession, profile_id: UUID, intention_id: UUID) -> None:
    if (
        await db.scalar(
            select(GuidingIntention.id).where(
                GuidingIntention.id == intention_id, GuidingIntention.profile_id == profile_id
            )
        )
        is None
    ):
        raise NotFoundError("Guiding intention")


async def owned_message(
    db: AsyncSession, profile_id: UUID, message_id: UUID, *, lock: bool = False
) -> PersonalMessage:
    if lock:
        await lock_owner(db, profile_id)
    query = select(PersonalMessage).where(
        PersonalMessage.profile_id == profile_id, PersonalMessage.id == message_id
    )
    if lock:
        query = query.with_for_update().execution_options(populate_existing=True)
    message = await db.scalar(query)
    if message is None:
        raise NotFoundError("Personal message")
    return message


async def create_message(
    db: AsyncSession, profile_id: UUID, payload: PersonalMessageCreate
) -> PersonalMessage:
    await lock_owner(db, profile_id)
    digest = fingerprint(payload, "client_message_id")
    if payload.client_message_id is not None:
        receipt = await db.get(MessageCreationReceipt, (profile_id, payload.client_message_id))
        if receipt is not None:
            if receipt.fingerprint != digest:
                raise ConflictError("client_message_id was already used with different content")
            previous = await db.get(PersonalMessage, receipt.message_id)
            if previous is None:
                raise ConflictError(
                    "The previously created message was deleted; it cannot be recreated by replay"
                )
            return previous
    if payload.goal_id is not None:
        await available_goal(db, profile_id, payload.goal_id)
    if payload.intention_id is not None:
        await validate_intention(db, profile_id, payload.intention_id)
    message = PersonalMessage(profile_id=profile_id, **payload.model_dump())
    db.add(message)
    if payload.client_message_id is not None:
        await db.flush()
        db.add(
            MessageCreationReceipt(
                profile_id=profile_id,
                client_message_id=payload.client_message_id,
                message_id=message.id,
                fingerprint=digest,
            )
        )
    await db.commit()
    await db.refresh(message)
    return message


async def update_message(
    db: AsyncSession, profile_id: UUID, message_id: UUID, payload: PersonalMessagePatch
) -> PersonalMessage:
    message = await owned_message(db, profile_id, message_id, lock=True)
    config = validated_patch(PersonalMessageCreate.model_validate(message), payload)
    if config.goal_id is not None and config.goal_id != message.goal_id:
        await available_goal(db, profile_id, config.goal_id)
    if config.intention_id is not None and config.intention_id != message.intention_id:
        await validate_intention(db, profile_id, config.intention_id)
    for name, value in config.model_dump().items():
        setattr(message, name, value)
    await db.commit()
    await db.refresh(message)
    return message


async def delete_message(db: AsyncSession, profile_id: UUID, message_id: UUID) -> None:
    message = await owned_message(db, profile_id, message_id, lock=True)
    await db.delete(message)
    await db.commit()
