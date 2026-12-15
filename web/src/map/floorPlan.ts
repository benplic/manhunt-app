import L from 'leaflet'

import { apiBaseUrl } from '../api/config'
import type { ArenaFloor, ArenaLandmark, FloorOverlay } from '../api/types'

export function overlayImageUrl(asset: string, apiBase: string = apiBaseUrl()): string | null {
  switch (asset) {
    case 'hide42_l1':
      return `${apiBase.replace(/\/$/, '')}/static/demo/hide42_l1.png`
    default:
      return null
  }
}

/** Leaflet `imageOverlay` / `setBounds` need a real LatLngBounds, not a corner tuple. */
export function imageOverlayBounds(overlay: FloorOverlay): L.LatLngBounds {
  return L.latLngBounds(
    [overlay.south_east.lat, overlay.north_west.lon],
    [overlay.north_west.lat, overlay.south_east.lon],
  )
}

export function resolveArenaFloor(
  floors: ArenaFloor[] | undefined,
  defaultFloorId: string | null | undefined,
  selectedFloorId: string | null,
): ArenaFloor | null {
  if (!floors?.length) {
    return null
  }
  if (selectedFloorId) {
    const pick = floors.find((row) => row.id === selectedFloorId)
    if (pick) {
      return pick
    }
  }
  if (defaultFloorId) {
    const pick = floors.find((row) => row.id === defaultFloorId)
    if (pick) {
      return pick
    }
  }
  return floors[0] ?? null
}

export function landmarksForFloor(floor: ArenaFloor | null): ArenaLandmark[] {
  return floor?.landmarks ?? []
}