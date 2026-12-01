from datetime import datetime
from typing import Any, Literal
from uuid import UUID

from app.schemas.mvp import ApiSchema


class ProfileExport(ApiSchema):
    version: Literal["eunora-profile-export-v1"] = "eunora-profile-export-v1"
    generated_at: datetime
    profile_id: UUID
    data: dict[str, list[dict[str, Any]]]
    retention: dict[str, int | str]
