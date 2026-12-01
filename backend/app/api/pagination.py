from dataclasses import dataclass
from typing import Annotated, Any

from fastapi import Depends, Query, Response
from sqlalchemy import Select, func, select
from sqlalchemy.ext.asyncio import AsyncSession

PAGINATION_RESPONSES: dict[int | str, dict[str, Any]] = {
    200: {
        "headers": {
            "X-Total-Count": {"schema": {"type": "integer", "minimum": 0}},
            "X-Limit": {"schema": {"type": "integer", "minimum": 1, "maximum": 100}},
            "X-Offset": {"schema": {"type": "integer", "minimum": 0, "maximum": 2_147_483_647}},
        }
    }
}


@dataclass(frozen=True, slots=True)
class PaginationParams:
    limit: int
    offset: int


def get_pagination(
    limit: Annotated[int, Query(ge=1, le=100)] = 50,
    offset: Annotated[int, Query(ge=0, le=2_147_483_647)] = 0,
) -> PaginationParams:
    return PaginationParams(limit=limit, offset=offset)


Pagination = Annotated[PaginationParams, Depends(get_pagination)]


async def paginate_collection[ModelT](
    db: AsyncSession,
    statement: Select[tuple[ModelT]],
    pagination: PaginationParams,
    response: Response,
) -> list[ModelT]:
    total = await db.scalar(select(func.count()).select_from(statement.order_by(None).subquery()))

    statement = statement.limit(pagination.limit).offset(pagination.offset)

    result = await db.scalars(statement)

    response.headers["X-Total-Count"] = str(total or 0)
    response.headers["X-Limit"] = str(pagination.limit)
    response.headers["X-Offset"] = str(pagination.offset)

    return list(result)
