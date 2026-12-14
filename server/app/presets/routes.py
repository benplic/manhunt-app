from fastapi import APIRouter

from app.presets.classic import CLASSIC_ID, CLASSIC_MODULES
from app.presets.incognito import INCOGNITO_BLURB, INCOGNITO_ID, INCOGNITO_MODULES

CLASSIC_BLURB = "Run, hide, and hunt inside a drawn arena."

router = APIRouter(prefix="/v1/presets", tags=["presets"])


@router.get("")
async def list_presets() -> list[dict]:
    return [
        {
            "id": CLASSIC_ID,
            "name": "Classic Manhunt",
            "blurb": CLASSIC_BLURB,
            "family": "short_term",
            "modules": CLASSIC_MODULES,
        },
        {
            "id": INCOGNITO_ID,
            "name": "Incognito",
            "blurb": INCOGNITO_BLURB,
            "family": "short_term",
            "modules": INCOGNITO_MODULES,
        },
    ]