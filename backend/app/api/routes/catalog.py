from fastapi import APIRouter

from app.api.dependencies import CurrentProfile
from app.api.responses import error_responses
from app.domain.preset_labels import PRESET_LABELS

router = APIRouter(prefix="/catalog", tags=["catalog"])


@router.get("/labels", responses=error_responses(401))
async def labels(_: CurrentProfile) -> dict[str, dict[str, str]]:
    return PRESET_LABELS
