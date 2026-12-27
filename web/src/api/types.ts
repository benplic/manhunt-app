/** Snake_case shapes matching the FastAPI JSON wire format. */

export type LatLon = {
  lat: number
  lon: number
}

export type ArenaZoneKind = 'safe' | 'out_of_bounds' | 'seeker_spawn'

export type ArenaZoneShape =
  | { type: 'circle'; center: LatLon; radius_m: number }
  | { type: 'polygon'; vertices: LatLon[] }

export type ArenaZone = {
  id: string
  name: string
  kind: ArenaZoneKind
  shape: ArenaZoneShape
}

export type UserDTO = {
  id: string
  display_name: string
  avatar_url: string | null
}

export type AuthOut = {
  access_token: string
  expires_at: string
  user: UserDTO
  refresh_token: string | null
  device_secret?: string | null
}

export type ApiErrorBody = {
  error: {
    code: string
    message: string
    details?: unknown
  }
}

export type FloorOverlay = {
  asset: string
  north_west: LatLon
  south_east: LatLon
  bearing_deg?: number
}

export type ArenaLandmark = {
  id: string
  name: string
  lat: number
  lon: number
  kind: string
}

export type ArenaFloor = {
  id: string
  name: string
  overlay?: FloorOverlay | null
  landmarks?: ArenaLandmark[]
}

export type ArenaOut = {
  id: string
  name: string
  boundary: LatLon[]
  boundary_circle?: {
    center: LatLon
    radius_m: number
  } | null
  zones: ArenaZone[]
  version?: number
  default_floor_id?: string | null
  floors?: ArenaFloor[]
}

export type GameCreated = {
  id: string
  join_code: string
  status: string
}

export type GameResult = {
  winner: string
  reason: string
  ended_at: string | null
}

export type RevealPin = {
  reveal_id: string
  player_id: string
  lat: number
  lon: number
  radius_m: number
  expires_in_s: number
  display_name: string
}

export type Banner = {
  banner_id: string
  tone: string
  title: string
  detail: string
  player_id: string | null
}

export type PowerUpRow = {
  id: string
  title: string
  cost: number
  role: string
  available: boolean
  cooldown_s?: number
  needs_target?: boolean
}

export type TimelineEvent = {
  seq: number
  type: string
  payload: Record<string, unknown>
}

export type GameEventsOut = {
  events: TimelineEvent[]
}

export type HintObject = {
  band?: string | null
  meters?: number | null
  name?: string | null
  bearing_deg?: number | null
}

export type ViewTimers = {
  head_start_s?: number
  time_limit_s?: number
  reveal_interval_s?: number | null
  next_reveal_in_s?: number | null
  /** Nil when Seeker reveal is Off. Countdown until hiders get the next seeker pulse. */
  seeker_reveal_interval_s?: number | null
  next_seeker_reveal_in_s?: number | null
  zone?: {
    radius_m: number
    next_radius_m: number
    shrinks_in_s: number
    interval_s: number
  } | null
}

/** Timed effect visible on the HUD (shield, lockdown, …). */
export type ActiveEffect = {
  type: string
  owner_id: string
  display_name: string
  remaining_s: number
}

/** Player view fields the web client consumes. */
export type PlayerView = {
  game_id: string
  join_code: string
  phase: string
  /** Seconds left in head_start (or null outside that phase). */
  phase_remaining_s?: number | null
  /** Seconds left on the hunt clock. */
  time_limit_remaining_s?: number | null
  game_elapsed_s?: number
  timers?: ViewTimers
  seeker_lock?: string | null
  spawn_lock?: {
    outside?: boolean
    holding?: boolean
    zones?: ArenaZone[]
  } | null
  power_ups?: PowerUpRow[]
  /** Public timed effects so seekers and hiders both see shield countdowns. */
  active_effects?: ActiveEffect[]
  you: {
    player_id: string
    role: string
    status: string
    is_host: boolean
    points?: number
    points_earned?: number
    /** String on older payloads; live server sends `{ band, meters, name, bearing_deg }`. */
    hint?: string | HintObject | null
    effects?: string[]
    /** Seconds left per effect type on you (including shared lockdown). */
    effect_remaining?: Record<string, number>
    taunt_cooldown_s?: number
    taunt_enabled?: boolean
    cooldowns?: Record<string, number>
    bounds?: {
      phase: string
      remaining_s: number | null
    }
  }
  players: Array<{
    player_id: string
    display_name: string
    role: string
    status: string
    is_host: boolean
    points?: number
    points_earned?: number
    /** True for a tagged hider who now hunts. Roles are already visible to every viewer. */
    converted_from_hider?: boolean
    location?: {
      lat: number
      lon: number
      accuracy_m: number
      at: string
      kind: string
    } | null
  }>
  reveals?: RevealPin[]
  banners?: Banner[]
  arena?: {
    name?: string
    boundary?: LatLon[]
    boundary_circle?: {
      center: LatLon
      radius_m: number
    } | null
    zones?: ArenaZone[]
    default_floor_id?: string | null
    floors?: ArenaFloor[]
  } | null
  result?: GameResult | null
}
