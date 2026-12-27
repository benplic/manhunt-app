import { describe, expect, it } from 'vitest'
import type { ArenaFloor } from '../api/types'
import {
  imageOverlayBounds,
  landmarksForFloor,
  overlayImageUrl,
  resolveArenaFloor,
} from './floorPlan'

describe('floorPlan helpers', () => {
  const floors: ArenaFloor[] = [
    {
      id: 'L1',
      name: 'Level 1',
      overlay: {
        asset: 'hide42_l1',
        north_west: { lat: 40.7356, lon: -73.87 },
        south_east: { lat: 40.734, lon: -73.8676 },
        bearing_deg: 0,
      },
      landmarks: [
        { id: 'a', name: 'Apple Store', lat: 40.7346, lon: -73.8685, kind: 'store' },
        { id: 'b', name: 'Food Court', lat: 40.735, lon: -73.869, kind: 'landmark' },
      ],
    },
  ]

  it('resolves default floor and overlay url', () => {
    const floor = resolveArenaFloor(floors, 'L1', null)
    expect(floor?.id).toBe('L1')
    expect(overlayImageUrl('hide42_l1', 'http://localhost:8000')).toBe(
      'http://localhost:8000/static/demo/hide42_l1.png',
    )
    const bounds = imageOverlayBounds(floor!.overlay!)
    expect(bounds.getSouthWest().lat).toBe(40.734)
    expect(bounds.getSouthWest().lng).toBe(-73.87)
    expect(bounds.getNorthEast().lat).toBe(40.7356)
    expect(bounds.getNorthEast().lng).toBe(-73.8676)
    expect(landmarksForFloor(floor)).toHaveLength(2)
  })
})