# MERC42 Mall Demo + Multi-Floor Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Ship reserved join code `MERC42` as an Incognito mall sample lobby (Queens Center–inspired arena, bots, pulse tags, custom floor-plan overlay + store pins), and add a host-toggleable multi-floor policy where leaving the hunt’s floors warns like out-of-bounds.

**Architecture:** Part A generalizes PARK42 sample machinery for `MERC42` + Incognito + pulse-capable demo bots. Part B adds arena `floors` / `landmarks` / image overlays rendered on iOS MapKit (and web Leaflet when present). Part C adds module `floors` with `enforced` toggle: when on, wrong/missing floor advances warning → countdown → hider auto-tag / seeker reveal (mirroring `zone_policy` OOB); when off, floor is advisory only (floor-ambiguous OK). Absolute Apple/IMDF indoor maps stay out of scope.

**Tech Stack:** FastAPI / pure engine modules / pytest; MapKit image overlays + landmark annotations on iOS; Leaflet `imageOverlay` on web if the view already maps arenas; demo PNG bundled or served as a static asset.

## Global Constraints

- **Scott (2026-12-14):** Reserved Incognito sample join code is **MERC42**, not HIDE42 or MALL42 (letters I/L are outside the join alphabet).
- `MERC42` is reserved exactly like `PARK42`: never emitted by `generate()`, never a rematch code, abandoned on restart (not crash-rebuilt).
- MERC42 uses preset `incognito` (`uwb_pulse`), not Classic QR.
- Demo arena center: Queens Center Mall, Elmhurst — `lat=40.7348`, `lon=-73.8688`. Circle/zone/shrink family matches PARK42 so bots keep working.
- Reuse the five stable sample bots (`sample-bot-1` … `sample-bot-5`).
- Demo controls remain host-only; gated off for `azure`/`prod`.
- **Floor enforcement (Scott, 2026-12-14):** Live games: leave the hunt’s floor set → wrong-floor warning like OOB (warning → countdown → hider auto-tag / seeker pin). Host-toggleable via `floors.enforced`. When `enforced` is false, floor-ambiguous play is allowed (no wrong-floor penalty; pulse ignores floor mismatch).
- Apple/IMDF indoor maps are **later**. MERC42 still ships a **custom** georeferenced floor-plan overlay (not Apple).
- Engine: `Clock` + `random.Random(seed)`; 111,320 m/degree; `is_decoy` off wire; no coords/tokens in logs.
- Do not rebuild Phase 0/1. No web demo panel. No horizon modes.
- Branch if implementing: `cursor/hide42-incognito-demo-2a9d`. Commit only when Scott asks.
- Parts A → B → C in order. Each part ends green on its own tests. Part C may land on a follow-on branch only if Scott splits the work; do not open Part C until A+B acceptance is true unless he says otherwise.

## File map

| Path | Part | Responsibility |
|------|------|----------------|
| `server/app/games/join_code.py` | A | Reserve `PARK42` + `MERC42` |
| `server/app/games/service.py` | A/B | Mall sample create/join; arena floors/landmarks/overlay |
| `server/app/main.py` | A | Abandon reserved samples on restart |
| `server/app/demo/bots.py` | A/C | Pulse tags; optional floor on bots |
| `server/app/demo/controls.py` | A/C | Pulse `force_tag`; demo floor switch for bots |
| `server/app/engine/modules/floors.py` | C | Wrong-floor OOB-like policy when enforced |
| `server/app/engine/state.py` | C | `floor_id`, `rel_alt_m`, `floor_phase`, … |
| `server/app/engine/views.py` | B/C | Expose floors/landmarks; floor timers/banners |
| `server/app/schemas/modules.py` | C | `floors` module schema + editor fields |
| `server/app/presets/incognito.py` | C | Default `floors.enforced` for Incognito (see Task 8) |
| `server/app/realtime/ws.py` | C | Accept `floor_id` / `rel_alt_m` on location |
| `server/assets/demo/hide42_l1.png` (or `ios` asset) | B | Drawn L1 floor plan |
| `ios/Manhunt/HuntMap.swift` (+ overlay helper) | B/C | Image overlay, landmark pins, floor switcher |
| `ios/Manhunt/Networking/FakeGameService.swift` | A/B | Seed MERC42 |
| `web/src/screens/LiveMap.tsx` | B | Landmark pins + imageOverlay when arena has overlays |
| Tests under `server/tests/api|demo|engine/` | A–C | Acceptance suites |

---

# Part A — MERC42 sample lobby (Incognito + pulse bots)

### Task 1: Reserve MERC42 in join-code generation

**Files:**
- Modify: `server/app/games/join_code.py`
- Modify: `server/tests/api/test_sample_lobby.py`
- Test: `test_generate_skips_reserved_sample_codes`

**Interfaces:**
- Produces: `SAMPLE_CODE = "PARK42"`, `INCOGNITO_SAMPLE_CODE = "MERC42"`, `RESERVED_SAMPLE_CODES = frozenset({SAMPLE_CODE, INCOGNITO_SAMPLE_CODE})`, `is_reserved_sample(raw: str) -> bool`

- [ ] **Step 1: Write the failing test**

```python
def test_generate_skips_reserved_sample_codes() -> None:
    assert generate(_Scripted("PARK42HUNT42")) == "HUNT42"  # type: ignore[arg-type]
    assert generate(_Scripted("MERC42HUNT42")) == "HUNT42"  # type: ignore[arg-type]
```

- [ ] **Step 2: Run test to verify it fails**

Run: `cd server && . .venv/bin/activate && pytest tests/api/test_sample_lobby.py::test_generate_skips_reserved_sample_codes -v`  
Expected: FAIL

- [ ] **Step 3: Write minimal implementation**

```python
# server/app/games/join_code.py
import random

ALPHABET = "ABCDEFGHJKMNPQRSTUVWXYZ23456789"
SAMPLE_CODE = "PARK42"
INCOGNITO_SAMPLE_CODE = "MERC42"
RESERVED_SAMPLE_CODES = frozenset({SAMPLE_CODE, INCOGNITO_SAMPLE_CODE})


def normalize(raw: str) -> str:
    return raw.strip().upper()


def is_valid(raw: str) -> bool:
    code = normalize(raw)
    return len(code) == 6 and all(ch in ALPHABET for ch in code)


def is_reserved_sample(raw: str) -> bool:
    return normalize(raw) in RESERVED_SAMPLE_CODES


def generate(rng: random.Random | None = None) -> str:
    rng = rng or random.SystemRandom()
    for _ in range(20):
        code = "".join(rng.choice(ALPHABET) for _ in range(6))
        if code not in RESERVED_SAMPLE_CODES:
            return code
    return "HUNT42"
```

- [ ] **Step 4: Run test to verify it passes**

Same pytest command. Expected: PASS

- [ ] **Step 5: Commit** (only if Scott asked)

```bash
git add server/app/games/join_code.py server/tests/api/test_sample_lobby.py
git commit -m "$(cat <<'EOF'
feat: reserve MERC42 alongside PARK42 in join-code generation

EOF
)"
```

---

### Task 2: MERC42 mall arena + sample create/join/retire/rematch/restart

**Files:**
- Modify: `server/app/games/service.py`
- Modify: `server/app/main.py`
- Create: `server/tests/api/test_merc42_sample_lobby.py`
- Modify: `server/tests/api/test_rematch_join_code.py`

**Interfaces:**
- Consumes: `INCOGNITO_SAMPLE_CODE`, `is_reserved_sample`, `incognito_preset`
- Produces: `_sample_mall_arena() -> dict`, `_create_incognito_sample(...) -> GameRow`

- [ ] **Step 1: Write the failing tests**

Create `server/tests/api/test_merc42_sample_lobby.py` with at least:

```python
def test_merc42_fills_bots_starts_with_incognito_and_mall(client: TestClient) -> None:
    headers = _headers(_auth(client, "Casey"))
    joined = client.post("/v1/games/join", headers=headers, json={"join_code": "MERC42"})
    assert joined.status_code == 200
    game_id = joined.json()["id"]
    body = client.get(f"/v1/games/{game_id}", headers=headers).json()
    assert body["you"]["is_host"] is True
    assert len(body["players"]) == 6
    assert body["lobby_starts_in_s"] == 30
    assert body["demo"] is not None
    game = client.app.state.manager.sessions[UUID(game_id)]
    assert game.state.preset["id"] == "incognito"
    assert game.state.preset["modules"]["tag_policy"]["method"] == "uwb_pulse"
    assert game.state.arena.name == "Sample mall"
    assert abs(game.state.arena.boundary_circle.center.lat - 40.7348) < 0.001
    assert abs(game.state.arena.boundary_circle.center.lon - (-73.8688)) < 0.001
    for _ in range(30):
        client.app.state.manager.tick_all()
    assert client.get(f"/v1/games/{game_id}", headers=headers).json()["phase"] == "head_start"


def test_merc42_rejects_host_name_matching_a_bot(client: TestClient) -> None: ...
def test_merc42_second_join_reuses_lobby(client: TestClient) -> None: ...
def test_merc42_join_recycles_a_started_sample(client: TestClient) -> None: ...
def test_merc42_uses_circle_zones_and_shrink(client: TestClient) -> None: ...
```

(Mirror the existing PARK42 cases in `test_sample_lobby.py` for the `...` bodies.)

Add rematch guard:

```python
def test_rematch_of_the_incognito_sample_does_not_reuse_merc42(client: TestClient) -> None:
    host = _auth(client, "Casey")
    ended = _ended_game(client, host)
    _set_code(client, ended["id"], "MERC42")
    client.app.state.manager.sessions[UUID(ended["id"])].state.join_code = "MERC42"
    rematch = client.post(f"/v1/games/{ended['id']}/rematch", headers=ended["headers"])
    assert rematch.status_code == 200
    assert rematch.json()["join_code"] != "MERC42"
```

- [ ] **Step 2: Run tests to verify they fail**

`pytest tests/api/test_merc42_sample_lobby.py tests/api/test_rematch_join_code.py::test_rematch_of_the_incognito_sample_does_not_reuse_merc42 -v`  
Expected: FAIL

- [ ] **Step 3: Write minimal implementation**

1. Import `INCOGNITO_SAMPLE_CODE`, `RESERVED_SAMPLE_CODES`, `is_reserved_sample`, `incognito_preset`.
2. Add `_sample_mall_arena()` — circle at `(40.7348, -73.8688)`, `radius_m=210`, zones named Service Corridor (spawn), Food Court (safe), Loading Dock (OOB). Zone UUIDs `...e001`–`...e003`.
3. `join()`: if `is_reserved_sample(code_norm)`, singleton recycle like PARK42; create via `_create_incognito_sample` when code is `MERC42`, else `_create_sample`.
4. `_rematch_code`: if `ended.join_code in RESERVED_SAMPLE_CODES` → `_unique_code`.
5. `_retire_sample`: message uses `row.join_code`.
6. `_create_incognito_sample`: copy `_create_sample` with `INCOGNITO_SAMPLE_CODE`, `_sample_mall_arena()`, and

```python
preset = incognito_preset(
    {
        "head_start": {"enabled": True, "duration": 60, "seeker_lock": "spawn_zone"},
        "zone_shrink": {"enabled": True, "every": 1, "shrink_to": 75, "min_radius_m": 60},
    }
)
```

7. `main.py` startup: `if is_reserved_sample(row.join_code): abandon`.

- [ ] **Step 4: Run tests to verify they pass**

Also keep `tests/api/test_sample_lobby.py` green.

- [ ] **Step 5: Commit** (only if Scott asked)

```bash
git commit -m "$(cat <<'EOF'
feat: add MERC42 Incognito sample lobby on a mall arena

EOF
)"
```

---

### Task 3: BotDriver and demo force_tag pulse on Incognito

**Files:**
- Modify: `server/app/demo/bots.py`, `server/app/demo/controls.py`
- Modify: `server/tests/demo/test_bot_driver.py`, `server/tests/demo/test_demo_controls.py`

**Interfaces:**
- Consumes: `session.claim_pulse(seeker_id, [(hider_id, peer_range_m)])`
- Produces: bots/`force_tag` succeed when `tag_policy.method == "uwb_pulse"`

- [ ] **Step 1: Write the failing tests**

Extend `test_bot_seeker_chases_and_tags_hider_even_with_human_seeker` to loop `("qr", 2.0)` and `("uwb_pulse", 3.0)` with pulse fields in `_setup_demo`.

Add `test_force_tag_works_on_merc42_pulse_demo` joining `MERC42`, `end_phase` twice into `active`, then `force_tag` → some hider `eliminated`.

- [ ] **Step 2: Run tests to verify they fail**

Expected: FAIL (QR path / TOKEN_INVALID)

- [ ] **Step 3: Write minimal implementation**

In `_maybe_tag` / `_force_tag`, branch:

```python
method = str(session.module_settings("tag_policy").get("method", "qr"))
if method == "uwb_pulse":
    peer = distance_m(seeker_pt, hider_pt)
    session.claim_pulse(seeker.player_id, [(hider_id, peer)])
else:
    # existing QR make_qr_token + claim_tag
```

- [ ] **Step 4: Run tests to verify they pass**

- [ ] **Step 5: Commit** (only if Scott asked)

```bash
git commit -m "$(cat <<'EOF'
feat: let demo bots and force_tag pulse-tag on Incognito samples

EOF
)"
```

---

### Task 4: FakeGameService MERC42 seed

**Files:**
- Modify: `ios/Manhunt/Networking/FakeGameService.swift`
- Modify: `ios/ManhuntTests/AppStoreTests.swift` (or DemoControlsTests)

- [ ] **Step 1: Write failing test** `testMerc42JoinsSeededIncognitoDemoLobby` — join `MERC42` → `demo != nil`, code `MERC42`.

- [ ] **Step 2: Run to fail** (`xcodebuild … -only-testing:…`). If no 18.4 sim, stop and say so.

- [ ] **Step 3: Implement** — seed second lobby UUID; rematch skips `Set(["PARK42","MERC42"])`.

- [ ] **Step 4: Run to pass**

- [ ] **Step 5: Commit** (only if Scott asked)

---

### Task 5: Part A verification + docs stub

- [ ] **Step 1:** Update `docs/agent/project-context.md` join-code / Demo rows for MERC42 (no coordinates in that file).
- [ ] **Step 2:** `cd server && . .venv/bin/activate && pytest -q && ruff check .`
- [ ] **Step 3:** Optional thin MERC42 case in `tests/sim/test_demo_game.py`.
- [ ] **Step 4:** Commit docs/sim only if Scott asked.

**Part A done when:** join `MERC42` yields Incognito mall demo with bots, 30s start, pulse force_tag, PARK42 still green.

---

# Part B — Demo floor plan overlay + store pins

### Task 6: Arena floors, landmarks, and overlay in snapshot + view

**Files:**
- Modify: `server/app/engine/arena.py` (parse/validate optional `floors` on arena dict)
- Modify: `server/app/games/service.py` (`_sample_mall_arena` includes L1 floor + landmarks)
- Modify: `server/app/engine/views.py` (pass floors/landmarks to clients; strip nothing secret)
- Create: `server/tests/engine/test_arena_floors.py` and assert MERC42 view in API test
- Add asset: `server/assets/demo/hide42_l1.png` **or** iOS asset catalog `Hide42L1` (prefer bundling a simple schematic PNG in-repo under `server/assets/demo/` and also copy/reference for iOS; if dual-bundle is painful, ship URL path `/static/demo/hide42_l1.png` from FastAPI StaticFiles for both clients)

**Interfaces:**
- Produces arena JSON shape:

```python
{
  "floors": [
    {
      "id": "L1",
      "name": "Level 1",
      "overlay": {
        "asset": "hide42_l1",  # client resolves bundle or /static/demo/hide42_l1.png
        "north_west": {"lat": 40.7356, "lon": -73.8700},
        "south_east": {"lat": 40.7340, "lon": -73.8676},
        "bearing_deg": 0.0,
      },
      "landmarks": [
        {"id": "food_court", "name": "Food Court", "lat": 40.7350, "lon": -73.8690, "kind": "landmark"},
        {"id": "center_court", "name": "Center Court", "lat": 40.7348, "lon": -73.8688, "kind": "landmark"},
        {"id": "apple", "name": "Apple Store", "lat": 40.7346, "lon": -73.8685, "kind": "store"},
        {"id": "parking", "name": "Parking Entrance", "lat": 40.7343, "lon": -73.8692, "kind": "entrance"},
        {"id": "restroom", "name": "Restrooms", "lat": 40.7351, "lon": -73.8686, "kind": "amenity"},
      ],
    }
  ],
  "default_floor_id": "L1",
}
```

Landmarks are **not** zones: no safe/OOB/tag effect. Cap ≤ 15 per floor in validator.

- [ ] **Step 1: Write failing tests**

```python
def test_sample_mall_arena_includes_l1_overlay_and_landmarks() -> None:
    arena = arena_from_dict(_sample_mall_arena())
    assert arena.default_floor_id == "L1"
    assert len(arena.floors) == 1
    assert arena.floors[0].id == "L1"
    assert arena.floors[0].overlay is not None
    assert len(arena.floors[0].landmarks) >= 5
    assert validate_arena(arena) == []


def test_merc42_view_exposes_floors_and_landmarks(client: TestClient) -> None:
    headers = _headers(_auth(client, "Casey"))
    gid = client.post("/v1/games/join", headers=headers, json={"join_code": "MERC42"}).json()["id"]
    view = client.get(f"/v1/games/{gid}", headers=headers).json()
    assert view["arena"]["default_floor_id"] == "L1"
    assert view["arena"]["floors"][0]["landmarks"][0]["name"]
    assert "overlay" in view["arena"]["floors"][0]
```

- [ ] **Step 2: Run to fail**

- [ ] **Step 3: Implement** parse/serialize on `Arena`; extend `_sample_mall_arena`; include in `build_view` arena payload. Draw a simple schematic PNG (corridors + labeled blobs is enough — not a licensed mall CAD). Mount static files if using URL.

- [ ] **Step 4: Run to pass**

- [ ] **Step 5: Commit** (only if Scott asked)

```bash
git commit -m "$(cat <<'EOF'
feat: attach L1 floor plan and store landmarks to MERC42 arena

EOF
)"
```

---

### Task 7: Clients render overlay + landmark pins

**Files:**
- Modify: `ios/Manhunt/HuntMap.swift` (and DTO decode for floors)
- Modify: `ios/Manhunt/Networking/DTOs.swift`
- Modify: `web/src/screens/LiveMap.tsx` + pin helper (landmarks only; web may skip image if asset fetch is awkward — prefer imageOverlay when `overlay` URL present)
- Test: iOS decode/unit test for floors JSON; web vitest that landmark layers are created when arena has landmarks

**Interfaces:**
- Consumes: `arena.floors`, `arena.default_floor_id`
- Produces: map shows floor-plan under pins; small non-interactive landmark markers; floor switcher UI stub if `floors.count > 1` (MERC42 ships 1 floor — switcher hidden until Part C adds L2 or live multi-floor arenas)

- [ ] **Step 1: Write failing client tests** (DTO decode + web landmark helper)

- [ ] **Step 2: Run to fail**

- [ ] **Step 3: Implement MapKit `MKOverlay` / annotation for landmarks; Leaflet `imageOverlay` + circleMarkers. Landmark pins must stay visually smaller than player pins and must not steal tap targets from players.

- [ ] **Step 4: Run to pass** (server suite always; iOS/web if available)

- [ ] **Step 5: Commit** (only if Scott asked)

**Part B done when:** MERC42 map shows the custom L1 plan and ≥5 store/orientation pins. Apple Indoor not used.

---

# Part C — Multi-floor policy (toggleable wrong-floor ≈ OOB)

### Task 8: `floors` module schema + preset defaults

**Files:**
- Modify: `server/app/schemas/modules.py`
- Modify: `server/app/presets/classic.py` (add defaults; `enforced: false`)
- Modify: `server/app/presets/incognito.py` (defaults; MERC42 override `enforced: true`)
- Modify: `server/app/engine/modules/__init__.py` / `MODULE_TYPES` registration
- Test: schema list includes `floors`; create classic keeps enforced false; MERC42 sample has enforced true

**Interfaces:**
- Produces module defaults:

```python
"floors": {
    "enforced": False,
    "wrong_floor_countdown": 15,  # same band as oob_countdown
    "hider_penalty": "auto_tag",  # mirror OOB hider
    "seeker_penalty": "forced_reveal",  # seeker pin while wrong-floor
    "unknown_grace_s": 30,  # lobby/head_start: no floor yet does not penalize until grace after active
}
```

Editor copy (verbatim):
- Toggle title: **Enforce floors**
- Blurb: **When on, leaving the hunt’s floors warns like out of bounds. When off, floor is optional for the map only.**

MERC42 `_create_incognito_sample` overrides: `"floors": {"enforced": True}`.

- [ ] **Step 1–4:** failing API/schema tests → implement → pass → commit if asked

---

### Task 9: Player floor state + location wire fields

**Files:**
- Modify: `server/app/engine/state.py` (`PlayerState.floor_id: str | None`, `rel_alt_m: float | None`, `floor_phase: str`, `floor_remaining_s: int | None`, `wrong_floor_revealed: bool`)
- Modify: `server/app/engine/session.py` `record_location` / synthetic location to accept optional floor fields
- Modify: `server/app/realtime/ws.py` location payload: optional `floor_id` (string), `rel_alt_m` (finite float)
- Modify: `server/app/engine/views.py` — `you.floor` / per-player `floor_id` when visibility allows; `you.bounds`-style `you.floor: {phase, remaining_s}`
- Test: location with floor_id sticks on player; omitted floor_id leaves previous; invalid types 422/ignore per existing location validation style

**Interfaces:**
- WS location payload addition: `{"lat", "lon", "accuracy_m", "floor_id"?: "L1", "rel_alt_m"?: 0.0}`
- View: `you.floor_id`, `you.floor: {"phase": "inside"|"warning"|"countdown"|"penalized", "remaining_s": int|null}`

- [ ] **Step 1–4:** TDD as above. Do not log floor coords/alt in plaintext beyond existing location rules (no lat/lon in logs; floor_id alone is OK at debug if already used for phase — prefer event types without coords).

---

### Task 10: `FloorsModule` — wrong-floor like OOB when enforced

**Files:**
- Create: `server/app/engine/modules/floors.py`
- Create: `server/tests/engine/test_floors_policy.py`
- Modify: module registration / session tick order (run after location apply; alongside or just after `zone_policy`)

**Behavior (locked):**

When `floors.enforced` is **false**: never change `floor_phase`; never emit wrong-floor events; pulse ignores floor (Task 11).

When **true**:
1. Allowed set = `{f.id for f in arena.floors}`. If arena has no floors, treat enforcement as no-op (misconfig).
2. Player is **on-floor** iff `player.floor_id` is in the allowed set.
3. Player is **wrong-floor** iff not on-floor (including `floor_id is None` after `unknown_grace_s` of active play with enforcement on).
4. Advance `floor_phase` with the same state machine as `_advance_bounds` in `zone_policy.py` (`inside` → `warning` → `countdown` → `penalized`), using `wrong_floor_countdown`.
5. Head start: warning only (no auto-tag), same as OOB during head start.
6. Hider + `penalized` + active → eliminate; emit event akin to OOB:

```python
s.emit(
    "wrong_floor",
    {
        "text": f"{player.display_name} was tagged on the wrong floor.",
        "announcement": "player_tagged_wrong_floor",
        "subject_name": player.display_name,
    },
    player_id=player.player_id,
    tone="warning",
)
```

7. Seeker + not inside → `wrong_floor_revealed = True` (exact pin like `oob_revealed`). Clear when back on-floor.
8. Returning to an allowed `floor_id` resets phase to `inside`.

- [ ] **Step 1: Write failing tests**

```python
def test_enforced_off_ignores_missing_floor() -> None: ...
def test_enforced_on_warns_then_auto_tags_hider() -> None: ...
def test_enforced_on_seeker_gets_wrong_floor_reveal() -> None: ...
def test_head_start_wrong_floor_warns_only() -> None: ...
def test_returning_to_allowed_floor_clears_penalty_path() -> None: ...
```

Use a tiny arena with `floors=[{id:"L1"},{id:"L2"}]` and `floors` module enforced true.

- [ ] **Step 2: Run to fail**

- [ ] **Step 3: Implement `FloorsModule`**

Reuse countdown helper pattern from `zone_policy._advance_bounds` (extract shared helper only if duplication is painful — YAGNI otherwise copy the 20-line machine).

- [ ] **Step 4: Run to pass**

- [ ] **Step 5: Commit** (only if Scott asked)

```bash
git commit -m "$(cat <<'EOF'
feat: add toggleable wrong-floor policy mirroring out-of-bounds

EOF
)"
```

---

### Task 11: Pulse / tag gate when floors enforced

**Files:**
- Modify: pulse/`require_tag_ok` path (tag_policy or floors `check_tag`)
- Test: `server/tests/engine/test_floors_pulse.py`

**Behavior:**
- `enforced` false → no floor check on pulse/tag.
- `enforced` true → seeker and target must share the same non-null `floor_id` in the allowed set; else `NEEDS_TARGET` or a dedicated code only if one already exists — prefer existing `NEEDS_TARGET` / `VALIDATION_FAILED` without new ErrorCode unless necessary. Document choice in test name.
- Cross-floor UWB range alone must not tag when enforced.

- [ ] **Step 1–4:** failing pulse tests → implement → pass → commit if asked

---

### Task 12: iOS floor reporting + wrong-floor HUD + host toggle

**Files:**
- iOS: location reporter sends `floor_id` (manual floor picker and/or relative altimeter after lobby calibration — **manual picker required for MVP**; altimeter assist is stretch in this task)
- iOS: Live HUD banner for wrong-floor (reuse OOB banner chrome with copy “Wrong floor”)
- iOS: preset/create rules toggle **Enforce floors** bound to `floors.enforced`
- Demo: bots default `floor_id="L1"`; optional demo control `bot_wrong_floor` later — not required if Task 10 unit tests cover engine
- Test: AppStore/DTO tests for floor fields; banner mapping for `wrong_floor` / `player_tagged_wrong_floor`

**MVP floor detection (locked for this plan):**
1. Lobby / live control: player selects current floor from arena floor list.
2. Optional: after “Calibrate at lobby,” `CMAltimeter` relative deltas suggest floor changes (±1) — must never silently override a manual pick without UI confirmation in v1.
3. Web: floor picker only (no barometer); Incognito pulse remains iPhone-required.

- [ ] **Step 1–4:** TDD client pieces → implement → pass what you can run → commit if asked

---

### Task 13: Part C + full verification

- [ ] **Step 1:** `pytest -q && ruff check .` from `server/`
- [ ] **Step 2:** iOS tests if simulator available; web `npm test` if Landmark/overlay touched
- [ ] **Step 3:** Update `docs/agent/project-context.md` — floors module, MERC42 overlay, enforced toggle; clear the “Not settled” multi-floor bullet
- [ ] **Step 4:** Say which suites you did not run

**Part C done when:** with `floors.enforced=true`, leaving allowed floors warns/counts down/penalizes like OOB; with `false`, no wrong-floor penalty and cross-floor pulse allowed; MERC42 defaults enforced on with L1 plan visible.

---

## Self-review

1. **Spec coverage:** MERC42 sample, pulse bots, mall arena, custom floor plan, store pins, wrong-floor≈OOB, host toggle, Apple IMDF deferred — each has a task.
2. **Placeholder scan:** Overlay asset is concrete (`hide42_l1`); landmark list named; module fields named; no TBD behavior.
3. **Type consistency:** `INCOGNITO_SAMPLE_CODE`, `floors.enforced`, `floor_phase`, `wrong_floor` event, `claim_pulse` — aligned across tasks.

## Out of scope

- Apple Indoor Maps / IMDF / Google Indoor SDK
- Automatic absolute floor ID without calibration or venue beacons
- Multi-story 3D engine geometry / elevator graphs
- Web Incognito pulse play
- Changing Home join placeholder copy
