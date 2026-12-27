from app.engine.modules.base import BaseModule
from app.engine.modules.blown_cover import BlownCoverModule
from app.engine.modules.effects import EffectsModule
from app.engine.modules.floors import FloorsModule
from app.engine.modules.head_start import HeadStartModule
from app.engine.modules.hot_cold import HotColdModule
from app.engine.modules.points import PointsModule
from app.engine.modules.power_ups import PowerUpsModule
from app.engine.modules.reveal_fuzzy import RevealFuzzyModule
from app.engine.modules.reveal_seekers import RevealSeekersModule
from app.engine.modules.roles import RolesModule
from app.engine.modules.signal_loss import SignalLossModule
from app.engine.modules.tag_policy import TagPolicyModule
from app.engine.modules.win import WinModule
from app.engine.modules.zone_policy import ZonePolicyModule
from app.engine.modules.zone_shrink import ZoneShrinkModule

MODULE_TYPES: dict[str, type[BaseModule]] = {
    "roles": RolesModule,
    "head_start": HeadStartModule,
    "reveal_fuzzy": RevealFuzzyModule,
    "reveal_seekers": RevealSeekersModule,
    "tag_policy": TagPolicyModule,
    "zone_policy": ZonePolicyModule,
    "zone_shrink": ZoneShrinkModule,
    "floors": FloorsModule,
    "signal_loss": SignalLossModule,
    "win": WinModule,
    "effects": EffectsModule,
    "points": PointsModule,
    "power_ups": PowerUpsModule,
    "hot_cold": HotColdModule,
    "blown_cover": BlownCoverModule,
}

__all__ = ["MODULE_TYPES", "BaseModule"]
