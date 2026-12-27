"""Arena snapshots and validation. Geometry is JSON, not PostGIS."""

from __future__ import annotations

import math
from dataclasses import dataclass, field
from enum import StrEnum
from typing import Any
from uuid import UUID, uuid4

from shapely.geometry import Polygon as ShapelyPolygon
from shapely.ops import unary_union

from app.engine.geo import (
    GeoPoint,
    circle_inside_play_area,
    circle_sample_ring,
    clip_polygon,
    geo_from_local,
    local_xy,
    polygon_inside_play_area,
    self_intersects,
)

PLAY_CIRCLE_STEPS = 64
PLAY_CIRCLE_MIN_M = 30.0
# Keep in sync with the iOS ArenaValidator and the web radius inputs.
PLAY_CIRCLE_MAX_M = 3000.0



class ZoneKind(StrEnum):
    SAFE = "safe"
    OUT_OF_BOUNDS = "out_of_bounds"
    SEEKER_SPAWN = "seeker_spawn"


MAX_LANDMARKS_PER_FLOOR = 15


@dataclass
class CircleShape:
    center: GeoPoint
    radius_m: float
    type: str = "circle"


@dataclass
class PolygonShape:
    vertices: list[GeoPoint]
    type: str = "polygon"


@dataclass
class ArenaZone:
    id: UUID
    name: str
    kind: ZoneKind
    shape: CircleShape | PolygonShape


@dataclass(frozen=True)
class FloorOverlay:
    asset: str
    north_west: GeoPoint
    south_east: GeoPoint
    bearing_deg: float


@dataclass(frozen=True)
class Landmark:
    id: str
    name: str
    lat: float
    lon: float
    kind: str


@dataclass
class ArenaFloor:
    id: str
    name: str
    overlay: FloorOverlay | None = None
    landmarks: list[Landmark] = field(default_factory=list)


@dataclass
class Arena:
    name: str
    boundary: list[GeoPoint]
    zones: list[ArenaZone] = field(default_factory=list)
    id: UUID | None = None
    boundary_circle: CircleShape | None = None
    floors: list[ArenaFloor] = field(default_factory=list)
    default_floor_id: str | None = None


@dataclass(frozen=True)
class ArenaIssue:
    code: str
    name: str

    def as_tuple(self) -> tuple[str, str]:
        return self.code, self.name


def point_from_dict(data: dict[str, Any]) -> GeoPoint:
    return GeoPoint(lat=float(data["lat"]), lon=float(data["lon"]))


def _point_to_dict(point: GeoPoint) -> dict[str, float]:
    return {"lat": point.lat, "lon": point.lon}


def _circle_from_dict(data: dict[str, Any]) -> CircleShape:
    return CircleShape(
        center=point_from_dict(data["center"]),
        radius_m=float(data["radius_m"]),
    )


def _shape_from_dict(shape_raw: dict[str, Any]) -> CircleShape | PolygonShape:
    if shape_raw["type"] == "circle":
        return _circle_from_dict(shape_raw)
    return PolygonShape(vertices=[point_from_dict(v) for v in shape_raw["vertices"]])


def _shape_to_dict(shape: CircleShape | PolygonShape) -> dict[str, Any]:
    if isinstance(shape, CircleShape):
        return {
            "type": "circle",
            "center": _point_to_dict(shape.center),
            "radius_m": shape.radius_m,
        }
    return {
        "type": "polygon",
        "vertices": [_point_to_dict(v) for v in shape.vertices],
    }


def _overlay_from_dict(data: dict[str, Any]) -> FloorOverlay:
    return FloorOverlay(
        asset=str(data["asset"]),
        north_west=point_from_dict(data["north_west"]),
        south_east=point_from_dict(data["south_east"]),
        bearing_deg=float(data.get("bearing_deg", 0.0)),
    )


def _overlay_to_dict(overlay: FloorOverlay) -> dict[str, Any]:
    return {
        "asset": overlay.asset,
        "north_west": _point_to_dict(overlay.north_west),
        "south_east": _point_to_dict(overlay.south_east),
        "bearing_deg": overlay.bearing_deg,
    }


def _landmark_from_dict(data: dict[str, Any]) -> Landmark:
    return Landmark(
        id=str(data["id"]),
        name=str(data["name"]),
        lat=float(data["lat"]),
        lon=float(data["lon"]),
        kind=str(data.get("kind", "landmark")),
    )


def _landmark_to_dict(landmark: Landmark) -> dict[str, Any]:
    return {
        "id": landmark.id,
        "name": landmark.name,
        "lat": landmark.lat,
        "lon": landmark.lon,
        "kind": landmark.kind,
    }


def _floor_from_dict(data: dict[str, Any]) -> ArenaFloor:
    raw_overlay = data.get("overlay")
    overlay = _overlay_from_dict(raw_overlay) if isinstance(raw_overlay, dict) else None
    landmarks = [_landmark_from_dict(item) for item in data.get("landmarks", [])]
    return ArenaFloor(
        id=str(data["id"]),
        name=str(data.get("name", data["id"])),
        overlay=overlay,
        landmarks=landmarks,
    )


def _floor_to_dict(floor: ArenaFloor) -> dict[str, Any]:
    payload: dict[str, Any] = {
        "id": floor.id,
        "name": floor.name,
        "landmarks": [_landmark_to_dict(item) for item in floor.landmarks],
    }
    if floor.overlay is not None:
        payload["overlay"] = _overlay_to_dict(floor.overlay)
    return payload


def _finite_lat_lon(lat: float, lon: float) -> bool:
    return (
        math.isfinite(lat)
        and math.isfinite(lon)
        and lat >= -90
        and lat <= 90
        and lon >= -180
        and lon <= 180
    )


def arena_from_dict(data: dict[str, Any]) -> Arena:
    zones = [
        ArenaZone(
            id=UUID(str(raw["id"])) if raw.get("id") else uuid4(),
            name=str(raw["name"]),
            kind=ZoneKind(raw["kind"]),
            shape=_shape_from_dict(raw["shape"]),
        )
        for raw in data.get("zones", [])
    ]
    arena_id = data.get("id")
    raw_circle = data.get("boundary_circle")
    boundary_circle: CircleShape | None = None
    if isinstance(raw_circle, dict) and "center" in raw_circle and "radius_m" in raw_circle:
        boundary_circle = _circle_from_dict(raw_circle)
    if boundary_circle is not None:
        if math.isfinite(boundary_circle.radius_m) and boundary_circle.radius_m > 0:
            boundary = circle_sample_ring(
                boundary_circle.center,
                boundary_circle.radius_m,
                steps=PLAY_CIRCLE_STEPS,
            )
        else:
            boundary = []
    else:
        boundary = [point_from_dict(v) for v in data.get("boundary", [])]
    floors = [_floor_from_dict(item) for item in data.get("floors", [])]
    default_floor_id = data.get("default_floor_id")
    return Arena(
        id=UUID(str(arena_id)) if arena_id else None,
        name=str(data.get("name", "")),
        boundary=boundary,
        zones=zones,
        boundary_circle=boundary_circle,
        floors=floors,
        default_floor_id=str(default_floor_id) if default_floor_id is not None else None,
    )


def arena_to_dict(arena: Arena) -> dict[str, Any]:
    zones = [
        {
            "id": str(zone.id),
            "name": zone.name,
            "kind": zone.kind.value,
            "shape": _shape_to_dict(zone.shape),
        }
        for zone in arena.zones
    ]
    payload: dict[str, Any] = {
        "name": arena.name,
        "boundary": [_point_to_dict(v) for v in arena.boundary],
        "zones": zones,
    }
    if arena.boundary_circle is not None:
        payload["boundary_circle"] = {
            "center": _point_to_dict(arena.boundary_circle.center),
            "radius_m": arena.boundary_circle.radius_m,
        }
    if arena.id:
        payload["id"] = str(arena.id)
    if arena.floors:
        payload["floors"] = [_floor_to_dict(item) for item in arena.floors]
    if arena.default_floor_id is not None:
        payload["default_floor_id"] = arena.default_floor_id
    return payload


def clip_zone(zone: ArenaZone, play: list[GeoPoint]) -> ArenaZone | None:
    if isinstance(zone.shape, PolygonShape):
        if polygon_inside_play_area(zone.shape.vertices, play):
            return zone
        clipped = clip_polygon(zone.shape.vertices, play)
        if clipped is None:
            return None
        return ArenaZone(
            id=zone.id,
            name=zone.name,
            kind=zone.kind,
            shape=PolygonShape(vertices=clipped),
        )
    if circle_inside_play_area(zone.shape.center, zone.shape.radius_m, play):
        return zone
    ring = circle_sample_ring(zone.shape.center, zone.shape.radius_m)
    clipped = clip_polygon(ring, play)
    if clipped is None:
        return None
    return ArenaZone(
        id=zone.id,
        name=zone.name,
        kind=zone.kind,
        shape=PolygonShape(vertices=clipped),
    )


def clip_arena(arena: Arena) -> Arena:
    if len(arena.boundary) < 3:
        return arena
    clipped_zones: list[ArenaZone] = []
    for zone in arena.zones:
        clipped = clip_zone(zone, arena.boundary)
        if clipped is not None:
            clipped_zones.append(clipped)
    # Out zones win over spawn and safe the same way the play boundary does:
    # the overlap is cut away. Spawn and safe are allowed to cover each other.
    origin = arena.boundary[0]
    obstacles = [zone for zone in clipped_zones if zone.kind == ZoneKind.OUT_OF_BOUNDS]
    final_zones: list[ArenaZone] = []
    for zone in clipped_zones:
        if zone.kind in {ZoneKind.SAFE, ZoneKind.SEEKER_SPAWN} and obstacles:
            cut = subtract_out_zones(zone, obstacles, origin)
            if cut is None:
                continue
            final_zones.append(cut)
        else:
            final_zones.append(zone)
    return Arena(
        id=arena.id,
        name=arena.name,
        boundary=arena.boundary,
        zones=final_zones,
        boundary_circle=arena.boundary_circle,
        floors=arena.floors,
        default_floor_id=arena.default_floor_id,
    )


def subtract_out_zones(
    zone: ArenaZone, obstacles: list[ArenaZone], origin: GeoPoint
) -> ArenaZone | None:
    """Remove out-of-bounds area from a spawn or safe zone.

    A hole (the out zone sits entirely inside) cannot be stored as a ring, so
    the original shape is kept. Live play still treats that ground as out.
    """
    cuts = [item for item in obstacles if item.kind == ZoneKind.OUT_OF_BOUNDS]
    if not cuts:
        return zone
    subject = _zone_polygon(zone, origin)
    cutter = unary_union([_zone_polygon(item, origin) for item in cuts])
    if subject.is_empty or cutter.is_empty:
        return zone
    if not subject.is_valid:
        subject = subject.buffer(0)
    if not cutter.is_valid:
        cutter = cutter.buffer(0)
    overlap = subject.intersection(cutter)
    if overlap.is_empty or overlap.area < 0.5:
        return zone
    diff = subject.difference(cutter)
    if diff.is_empty or diff.area < 1.0:
        return None
    if diff.geom_type == "GeometryCollection":
        polygons = [geom for geom in diff.geoms if geom.geom_type == "Polygon"]
        if not polygons:
            return None
        diff = max(polygons, key=lambda geom: geom.area)
    if diff.geom_type == "MultiPolygon":
        diff = max(diff.geoms, key=lambda geom: geom.area)
    if diff.geom_type != "Polygon" or diff.area < 1.0:
        return None
    if list(diff.interiors):
        return zone
    ring = [geo_from_local(x, y, origin) for x, y in list(diff.exterior.coords)[:-1]]
    if len(ring) < 3:
        return None
    return ArenaZone(
        id=zone.id,
        name=zone.name,
        kind=zone.kind,
        shape=PolygonShape(vertices=ring),
    )


def _zone_polygon(zone: ArenaZone, origin: GeoPoint) -> ShapelyPolygon:
    if isinstance(zone.shape, CircleShape):
        ring = circle_sample_ring(zone.shape.center, zone.shape.radius_m, steps=32)
    else:
        ring = zone.shape.vertices
    return ShapelyPolygon([local_xy(point, origin) for point in ring])


def validate_arena(arena: Arena) -> list[ArenaIssue]:
    issues: list[ArenaIssue] = []
    if arena.boundary_circle is not None:
        center = arena.boundary_circle.center
        radius = arena.boundary_circle.radius_m
        if (
            not math.isfinite(center.lat)
            or not math.isfinite(center.lon)
            or center.lat < -90
            or center.lat > 90
            or center.lon < -180
            or center.lon > 180
            or not math.isfinite(radius)
            or radius < PLAY_CIRCLE_MIN_M
            or radius > PLAY_CIRCLE_MAX_M
        ):
            issues.append(ArenaIssue("play_area_radius_invalid", "Play area"))
            return issues
    if len(arena.boundary) < 3:
        issues.append(ArenaIssue("play_area_too_small", "Play area"))
        return issues
    if self_intersects(arena.boundary):
        issues.append(ArenaIssue("self_intersection", "Play area"))
    if len(arena.zones) > 30:
        issues.append(ArenaIssue("too_many_zones", "Play area"))
    for zone in arena.zones:
        if isinstance(zone.shape, PolygonShape):
            if len(zone.shape.vertices) < 3 or len(zone.shape.vertices) > 100:
                issues.append(ArenaIssue("outside_play_area", zone.name))
                continue
            if self_intersects(zone.shape.vertices):
                issues.append(ArenaIssue("self_intersection", zone.name))
            if not polygon_inside_play_area(zone.shape.vertices, arena.boundary):
                issues.append(ArenaIssue("outside_play_area", zone.name))
        else:
            if zone.shape.radius_m < 2 or zone.shape.radius_m > 500:
                issues.append(ArenaIssue("outside_play_area", zone.name))
                continue
            if not circle_inside_play_area(zone.shape.center, zone.shape.radius_m, arena.boundary):
                issues.append(ArenaIssue("outside_play_area", zone.name))
    floor_ids = {item.id for item in arena.floors}
    if arena.floors:
        if not arena.default_floor_id or arena.default_floor_id not in floor_ids:
            issues.append(ArenaIssue("floor_default_invalid", "Floors"))
    for floor in arena.floors:
        if len(floor.landmarks) > MAX_LANDMARKS_PER_FLOOR:
            issues.append(ArenaIssue("too_many_landmarks", floor.name))
        if floor.overlay is not None:
            if not _finite_lat_lon(
                floor.overlay.north_west.lat,
                floor.overlay.north_west.lon,
            ) or not _finite_lat_lon(
                floor.overlay.south_east.lat,
                floor.overlay.south_east.lon,
            ):
                issues.append(ArenaIssue("overlay_coords_invalid", floor.name))
            if not math.isfinite(floor.overlay.bearing_deg):
                issues.append(ArenaIssue("overlay_bearing_invalid", floor.name))
        for landmark in floor.landmarks:
            if not _finite_lat_lon(landmark.lat, landmark.lon):
                issues.append(ArenaIssue("landmark_coords_invalid", landmark.name))
    return issues
