from uuid import UUID

from fastapi import APIRouter, Depends
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.auth.text_policy import assert_label_allowed
from app.db.models import RulePreset
from app.errors import ApiError, ErrorCode
from app.schemas.modules import SCHEMAS

router = APIRouter(prefix="/v1", tags=["schemas"])


@router.get("/modules")
async def list_modules() -> dict:
    # `order` is the form order. Dict key order is not part of the contract.
    return {"modules": SCHEMAS, "order": list(SCHEMAS)}


def bind_preset_save(get_session, current_user):
    extra = APIRouter(prefix="/v1/presets", tags=["presets"])

    @extra.post("/saved")
    async def save_preset(
        body: dict,
        session: AsyncSession = Depends(get_session),
        user=Depends(current_user),
    ) -> dict:
        modules = body.get("modules") or {}
        if not isinstance(modules, dict):
            raise ApiError(
                ErrorCode.VALIDATION_FAILED, "modules must be an object.", status_code=422
            )
        from app.presets.classic import CLASSIC_MODULES, validate_override_keys, validate_rule_edits
        from app.presets.incognito import INCOGNITO_MODULES, validate_incognito_rule_edits

        validate_override_keys(INCOGNITO_MODULES, modules)
        if all(key in CLASSIC_MODULES for key in modules):
            validate_rule_edits(modules)
        else:
            validate_incognito_rule_edits(modules)
        preset_name = assert_label_allowed(str(body.get("name", "Custom")), field="Preset name")
        row = RulePreset(
            owner_id=user.id,
            name=preset_name,
            modules=modules,
        )
        session.add(row)
        await session.commit()
        await session.refresh(row)
        return {"id": str(row.id), "name": row.name, "modules": row.modules}

    @extra.get("/saved")
    async def list_saved(
        session: AsyncSession = Depends(get_session),
        user=Depends(current_user),
    ) -> list[dict]:
        rows = (
            await session.execute(select(RulePreset).where(RulePreset.owner_id == user.id))
        ).scalars()
        return [{"id": str(r.id), "name": r.name, "modules": r.modules} for r in rows]

    @extra.put("/saved/{preset_id}")
    async def update_preset(
        preset_id: UUID,
        body: dict,
        session: AsyncSession = Depends(get_session),
        user=Depends(current_user),
    ) -> dict:
        row = await _owned_preset(session, user.id, preset_id)
        modules = body.get("modules") or {}
        if not isinstance(modules, dict):
            raise ApiError(
                ErrorCode.VALIDATION_FAILED, "modules must be an object.", status_code=422
            )
        from app.presets.classic import CLASSIC_MODULES, validate_override_keys, validate_rule_edits
        from app.presets.incognito import INCOGNITO_MODULES, validate_incognito_rule_edits

        validate_override_keys(INCOGNITO_MODULES, modules)
        if all(key in CLASSIC_MODULES for key in modules):
            validate_rule_edits(modules)
        else:
            validate_incognito_rule_edits(modules)
        row.name = assert_label_allowed(str(body.get("name", "Custom")), field="Preset name")
        row.modules = modules
        row.version += 1
        await session.commit()
        await session.refresh(row)
        return {"id": str(row.id), "name": row.name, "modules": row.modules}

    @extra.delete("/saved/{preset_id}")
    async def delete_preset(
        preset_id: UUID,
        session: AsyncSession = Depends(get_session),
        user=Depends(current_user),
    ) -> dict:
        row = await _owned_preset(session, user.id, preset_id)
        await session.delete(row)
        await session.commit()
        return {"ok": True}

    return extra


async def _owned_preset(session: AsyncSession, user_id: UUID, preset_id: UUID) -> RulePreset:
    row = await session.get(RulePreset, preset_id)
    if row is None:
        raise ApiError(ErrorCode.NOT_FOUND, "Preset not found.", status_code=404)
    if row.owner_id != user_id:
        raise ApiError(ErrorCode.FORBIDDEN, "Not your preset.", status_code=403)
    return row
