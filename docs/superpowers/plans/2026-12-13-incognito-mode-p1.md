# Incognito Mode P1 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Ship Incognito P1 — Short-term/Long-term home cards, `incognito` preset (Teams), UWB bubble pulse with cooldown/reset-on-hit, Dark map defaults, soft lobby + 5 m stigma, hidden public role labels, anonymous tag announces for uninvolved players, iOS-only play.

**Architecture:** New built-in preset `incognito` (module composition like Classic). Extend `tag_policy` for `method: "uwb_pulse"` (Incognito only; Classic stays `qr`). `build_view` + per-recipient event serialization enforce secrecy. iOS restores Nearby Interaction **only** when `tag_method` is pulse. Web does not play Incognito.

**Tech Stack:** FastAPI / pure engine modules / pytest; SwiftUI iOS 18; existing WebSocket `PlayerView` + events.

**Spec:** `docs/superpowers/specs/2026-12-13-incognito-mode-design.md`  
**Follow-on:** P2/P3 get their own plans when opened (cone/Scope/blown cover/Blind Lobby; FFA/Assigned Targets/stealth kit).

## Global Constraints

- Classic stays QR-only; do not restore UWB into Classic.
- Incognito play is iOS-only in P1; web shows iPhone-required for that submode.
- Server is the only rules engine; outbound state through `build_view`.
- Engine: `Clock` + `random.Random(seed)`; distances 111,320 m/degree; no coords/tokens in logs.
- New `ErrorCode` values land in `server/app/errors.py` and `ios/Manhunt/Domain/ErrorCode.swift` together.
- iOS sources via synchronized folders; do not add Swift file refs to `project.pbxproj`.
- Mode select blurbs (verbatim from spec):
  - Short-term: “One-session games in a park or plaza you draw.”
  - Long-term: “Days-or-weeks hunts for a class, club, or friend group.”
  - Classic: “Run, hide, and hunt inside a drawn arena.”
  - Incognito: “Blend in and pulse-tag up close — best for crowded areas.”
  - CTF: “Grab the flag and bring it home.”
  - Senior Assassin: “Assigned targets across campus — weeks, not minutes.”
  - College game: “Season-long cohort play for a school or club.”
- Working title remains **Incognito** until Scott renames.
- Do not implement P2/P3 features in this plan (cone, Scope, blown cover, Blind Lobby, FFA, Assigned Targets, stealth kit spectacle).

## File map (P1)

| Path | Responsibility |
|------|----------------|
| `server/app/presets/incognito.py` | Built-in Incognito modules + validate helpers |
| `server/app/presets/classic.py` | Unchanged Classic defaults |
| `server/app/presets/registry.py` | Resolve preset id → factory (classic \| incognito) |
| `server/app/presets/routes.py` | List both built-ins + blurbs/family metadata |
| `server/app/games/service.py` | Create accepts `incognito` |
| `server/app/schemas/modules.py` | `tag_policy.method` allows `uwb_pulse` for Incognito schema path; pulse fields |
| `server/app/engine/modules/tag_policy.py` | Pulse check/apply + cooldown |
| `server/app/engine/modules/base.py` | `TagClaim` pulse fields (`peer_ranges`, `volume`) |
| `server/app/engine/modules/roles_secrecy.py` or settings on existing | `show_roles_globally` pack field (teams P1) |
| `server/app/engine/views.py` | Dark reveals; redact other roles/names when secrecy on |
| `server/app/engine/events.py` + `realtime/manager.py` | Per-recipient tag announce strip |
| `server/app/games/routes.py` | `POST .../tags/pulse` |
| `server/app/engine/modules/lobby_proximity.py` (or signal path) | 5 m stigma private flag/event |
| `ios/Manhunt/HomeView.swift` + `AppStore.swift` | Family cards → submodes |
| `ios/Manhunt/CreateGameView.swift` | Incognito create |
| `ios/Manhunt/Location/UWBRanger.swift` | NI ranging (Incognito only) |
| `ios/Manhunt/LiveHUD` / tag chrome | Pulse button when `tag_method == uwb_pulse` |
| `web/src/screens/Home.tsx` (light) | Optional: don’t advertise Incognito play; or “iPhone required” if listed |

---

### Task 1: Incognito preset + create/list API

**Files:**
- Create: `server/app/presets/incognito.py`
- Create: `server/app/presets/registry.py`
- Modify: `server/app/presets/routes.py`
- Modify: `server/app/games/service.py` (create branch on `preset_id`)
- Test: `server/tests/api/test_incognito_preset.py`

**Interfaces:**
- Produces: `INCOGNITO_ID = "incognito"`, `incognito_preset(overrides=None, *, validate=False) -> dict`, `resolve_preset(preset_id, overrides) -> dict`

- [ ] **Step 1: Write the failing test**

```python
# server/tests/api/test_incognito_preset.py
from uuid import uuid4
from fastapi.testclient import TestClient
from tests.engine.helpers import square
from app.engine.arena import arena_to_dict


def _auth(client: TestClient, name: str = "Casey") -> dict:
    return client.post(
        "/v1/auth/dev",
        json={"display_name": name, "installation_id": str(uuid4()), "age": 18},
    ).json()


def test_list_presets_includes_incognito(client: TestClient) -> None:
    body = client.get("/v1/presets").json()
    ids = {p["id"] for p in body}
    assert ids >= {"classic", "incognito"}
    incognito = next(p for p in body if p["id"] == "incognito")
    assert "crowded" in incognito["blurb"].lower()
    assert incognito["modules"]["tag_policy"]["method"] == "uwb_pulse"
    assert incognito["modules"]["reveal_fuzzy"]["location_mode"] == "off"  # Dark default


def test_create_incognito_game(client: TestClient) -> None:
    token = _auth(client)["access_token"]
    headers = {"Authorization": f"Bearer {token}"}
    arena = client.post(
        "/v1/arenas",
        headers=headers,
        json={"name": "Plaza", "data": arena_to_dict(square())},
    ).json()
    game = client.post(
        "/v1/games",
        headers=headers,
        json={"arena_id": arena["id"], "preset_id": "incognito", "overrides": {}},
    )
    assert game.status_code == 200
    assert game.json()["tag_method"] == "uwb_pulse"
```

- [ ] **Step 2: Run test to verify it fails**

Run: `cd server && . .venv/bin/activate && pytest tests/api/test_incognito_preset.py -q`  
Expected: FAIL (unknown preset / list missing incognito)

- [ ] **Step 3: Implement preset + registry + wire create/list**

`incognito.py` defaults (Teams P1): copy Classic modules, then set at least:

```python
INCOGNITO_ID = "incognito"
INCOGNITO_BLURB = "Blend in and pulse-tag up close — best for crowded areas."

# deltas from classic:
# tag_policy.method = "uwb_pulse"
# tag_policy.radius_m = 3 (bubble)
# tag_policy.pulse_cooldown_s = 20
# tag_policy.volume = "bubble"
# reveal_fuzzy.location_mode = "off"  # Dark
# reveal_seekers.location_mode = "off"
# hot_cold.enabled = False
# power_ups.enabled = False  # stealth kit is P3; P1 has no chase loadout
# roles.show_roles_globally = False
# roles.hunt_structure = "teams"  # pack field; only teams honored in P1
```

`registry.py`:

```python
def resolve_preset(preset_id: str, overrides=None, *, validate=False) -> dict:
    if preset_id == CLASSIC_ID:
        return classic_preset(overrides, validate=validate)
    if preset_id == INCOGNITO_ID:
        return incognito_preset(overrides, validate=validate)
    raise ApiError(ErrorCode.PRESET_NOT_FOUND, "Unknown preset.", status_code=404)
```

Update `list_presets` to return classic + incognito with `blurb` and `family: "short_term"`.  
Update `GameService.create` to call `resolve_preset` instead of Classic-only check.

- [ ] **Step 4: Run tests**

Run: `pytest tests/api/test_incognito_preset.py -q`  
Expected: PASS

- [ ] **Step 5: Commit** (only when Scott authorizes)

```bash
git add server/app/presets/incognito.py server/app/presets/registry.py \
  server/app/presets/routes.py server/app/games/service.py \
  server/tests/api/test_incognito_preset.py
git commit -m "$(cat <<'EOF'
feat: add Incognito built-in preset and create path

EOF
)"
```

---

### Task 2: Module schema + roles secrecy field + Dark timers in view

**Files:**
- Modify: `server/app/schemas/modules.py` (`tag_policy`, `roles`)
- Modify: `server/app/presets/incognito.py` (ensure fields exist in defaults)
- Modify: `server/app/engine/views.py` (`_player_row` role redaction; empty reveals when Dark)
- Test: `server/tests/engine/test_incognito_views.py`

**Interfaces:**
- Consumes: Incognito preset modules from Task 1
- Produces: view rows omit other players’ `role` when `show_roles_globally` is false (viewer still sees `you.role`); Dark → no timed hunt reveals

- [ ] **Step 1: Failing tests**

```python
def test_incognito_hides_other_roles_when_secrecy_on():
    # build session from incognito_preset(); assign seeker+hider; build_view for hider
    # assert viewer you.role == "hider"
    # assert other player row has role None or "hidden" (pick one; use null)
    ...

def test_incognito_dark_map_has_no_reveal_pins_after_interval():
    # tick past classic reveal interval; reveals list for seeker stays empty
    ...
```

- [ ] **Step 2: Run — expect FAIL**

- [ ] **Step 3: Implement**
  - Add `roles.show_roles_globally: bool` (default false in Incognito, true/ignored in Classic).
  - Add `roles.hunt_structure` enum `teams` only accepted in P1 validation for Incognito (`ffa` / `assigned_targets` → 422 with clear message “P2/P3”).
  - In `_player_row`, if not `show_roles_globally` and `other.id != viewer.id` and preset is Incognito (detect via `tag_method == "uwb_pulse"` or preset id on session): set `"role": None` (document contract).
  - Ensure Incognito reveal modules with `location_mode: "off"` never emit pins (fix reveal module already no-ops).

- [ ] **Step 4: Pass + commit when authorized**

---

### Task 3: Anonymous tag announces for uninvolved players

**Files:**
- Modify: `server/app/engine/modules/tag_policy.py` (payload includes `tagger_id`, `target_id`, keep `subject_name` for involved)
- Modify: `server/app/realtime/manager.py` (`serialize_event` → `serialize_event_for(event, viewer_id)`)
- Modify: `server/app/engine/events.py` if needed
- Test: `server/tests/engine/test_incognito_tag_announce.py` + WS sim if one exists for tags

**Interfaces:**
- Produces: Involved recipients get `subject_name` + named text; others get `announcement: "player_tagged"` (or `"tag_occurred"`), `subject_name: null`, text like “A tag happened nearby.”

- [ ] **Step 1: Failing test**

```python
def test_incognito_tag_announce_hides_names_from_bystanders():
    # three players; seeker tags hider; serialize for bystander
    # assert subject_name is None and "tagged" name strings absent from text
    # serialize for seeker and hider: subject_name present
    ...
```

Only apply stripping when `tag_method == "uwb_pulse"` (Incognito). Classic keeps today’s named announce.

- [ ] **Step 2–4: Implement filter in broadcast path; pass; commit when authorized**

---

### Task 4: UWB pulse claim — engine

**Files:**
- Modify: `server/app/engine/modules/base.py` (`TagClaim`)
- Modify: `server/app/engine/modules/tag_policy.py`
- Modify: `server/app/engine/session.py` (log pulse fields for recovery)
- Modify: `server/app/engine/recovery.py`
- Test: `server/tests/engine/test_pulse_tag.py`

**Interfaces:**
- Consumes: `TagClaim(seeker_id, hider_id, *, peer_range_m, seeker_lat/lng accuracy, …)`  
- Produces: success eliminate/convert; fail `NEEDS_TARGET` / `NOT_IN_RANGE` / `NOT_IN_PAIRING_RANGE` / `COOLING_DOWN`

- [ ] **Step 1: Failing tests**

```python
def test_pulse_tags_nearest_hider_in_bubble():
    ...

def test_pulse_no_eligible_returns_needs_target():
    ...

def test_pulse_cooldown_blocks_then_success_resets():
    # after success, next pulse immediately allowed; after miss, cooldown applies
    ...

def test_classic_qr_unchanged():
    # method qr still requires qr_token; pulse claim rejected
    ...
```

- [ ] **Step 2: Run — FAIL**

- [ ] **Step 3: Minimal implementation**

```python
# tag_policy.check_tag sketch for method == "uwb_pulse":
# - phase active, seeker role, target hider active (Teams P1)
# - claim.peer_range_m is not None and <= radius_m
# - GPS pairing: distance(seeker, hider) <= pairing_m and both accuracy ok
# - cooldown: if game_elapsed < player.pulse_ready_at_s → COOLING_DOWN
# apply_tag:
# - existing eliminate/convert
# - set seeker.pulse_ready_at_s = None  # reset cooldown on success
# on miss path (API resolves target first): if no candidate → NEEDS_TARGET
# on attempted pulse with candidates but rejected: set pulse_ready_at_s = now + cooldown
```

Add `pulse_ready_at_s` on `PlayerState` (or reuse `cooldowns["pulse"]`).

P1 volume is **bubble only**; ignore cone heading if present.

- [ ] **Step 4: Pass + commit when authorized**

---

### Task 5: HTTP `POST /games/{id}/tags/pulse` + recovery

**Files:**
- Modify: `server/app/games/routes.py`
- Modify: `server/app/games/service.py`
- Test: `server/tests/api/test_pulse_tag.py`

**Interfaces:**
- Body: `{ "candidates": [ {"player_id": "...", "range_m": 2.1}, ... ] }`  
  Server picks nearest eligible ≤ `radius_m`, then `claim_tag`.  
- Never trust client-selected victim alone without range evidence.

- [ ] **Step 1–4:** TDD route; reject when `tag_method != uwb_pulse`; Classic QR route unchanged.

---

### Task 6: Lobby 5 m soft stigma

**Files:**
- Modify: location handling so Incognito lobby still accepts fixes (engine may store them without putting pins in `build_view`)
- Modify: `build_view` `you` → `proximity_warning: bool` OR private event `lobby_too_close`
- Test: `server/tests/engine/test_lobby_proximity.py`

**Interfaces:**
- Produces: private warning only; copy “You may be too close to someone...”; never names the other player; no public map pins in lobby.

- [ ] **Step 1:** Test two lobby players within 5 m with good accuracy → each view has warning true; third far away false.

- [ ] **Step 2–4:** Implement distance check on lobby locations for Incognito games only; Classic lobby behavior unchanged (still omit locations from view).

---

### Task 7: iOS home family cards + blurbs

**Files:**
- Modify: `ios/Manhunt/HomeView.swift`
- Modify: `ios/Manhunt/Store/AppStore.swift` (navigation: family → submode → create)
- Test: `ios/ManhuntTests/` (home navigation / copy tests as existing style allows)

- [ ] **Step 1:** Failing test or UI test asserting Short-term / Long-term cards and Incognito blurb contains “crowded”.

- [ ] **Step 2–4:** Replace single “New game” jump with:
  1. Short-term / Long-term cards + blurbs from Global Constraints  
  2. Short-term: Classic, Incognito (CTF Coming soon)  
  3. Long-term: Coming soon stubs  
  Arenas remain shared; presets button becomes mode-aware (Classic packs vs Incognito packs stub).

Keep join-with-code on home.

---

### Task 8: iOS create + lobby for Incognito

**Files:**
- Modify: `CreateGameView.swift`, `LobbyView.swift`, `LobbyRuleDraft.swift`, `FakeGameService.swift`, `APIClient` create body
- Test: AppStore / create tests with `presetID: "incognito"`

- [ ] Ensure create sends `preset_id: "incognito"`.
- [ ] Lobby rule editor loads Incognito modules; `show_roles_globally` editable; Blind Lobby control **not** in P1.
- [ ] Live HUD: when `tagMethod == uwbPulse`, show **Pulse** not QR scan/show.

---

### Task 9: iOS UWB ranger + pulse action (Incognito only)

**Files:**
- Create: `ios/Manhunt/Location/UWBRanger.swift`
- Modify: Info.plist usage strings if required for Nearby Interaction
- Modify: `AppStore` / live service `claimPulse(candidates:)`
- Test: unit tests with fake ranger distances; do not require two physical phones in CI

**Interfaces:**
- Produces: list of `{playerId, rangeM}` from NI sessions against roster discovery tokens the server already can mint (reuse old UWB peer token pattern from git history if present; otherwise minimal opaque peer ids exchanged over WS — keep P1 minimal: host/server issues `uwb_peer` material in view for active opponents only when `tag_method == uwb_pulse`).

- [ ] **Step 1:** Test pulse button disabled when ranger empty; claim called with nearest candidate when in range.

- [ ] **Step 2–4:** Implement ranger gated on Incognito live phase; tear down on Classic / leave game. Map `NEEDS_TARGET` → “No target”.

**Note:** Re-read playtest-2 UWB deletion commits for prior shapes; do not reintroduce Classic UWB method enum.

---

### Task 10: Web gate + docs touch-up

**Files:**
- Modify: `web/src/screens/Home.tsx` / create flow — do not offer Incognito play; if Short-term list appears later, show iPhone required
- Modify: `docs/agent/project-context.md` — point at spec + P1 plan; UWB Classic ban remains
- Modify: `docs/superpowers/plans/2026-11-09-remaining-benchmarks.md` only if Scott asks to track Incognito (do not mark human gates done)

- [ ] **Step 1–4:** Web test that create still uses classic; optional copy test for iPhone-required string if UI added.

---

### Task 11: Full verification

- [ ] **Server:** `cd server && . .venv/bin/activate && pytest -q && ruff check .`
- [ ] **iOS** (machine with 18.4/18.5 sim):  
  `xcodebuild test -project ios/Manhunt.xcodeproj -scheme Manhunt -destination 'platform=iOS Simulator,name=iPhone 16 Pro,OS=18.4'`  
  (or installed runtime GA uses)
- [ ] **Web:** `cd web && npm test && npm run build`
- [ ] Confirm Classic QR path tests still pass; no UWB in Classic schema enum for create-classic.

---

## P2 / P3 (not this plan)

When opening the next plan, start from the spec phasing table: cone/Scope/blown cover presets/Blind Lobby behavior/FF; then FFA/Assigned Targets/stealth kit. Do not sneak them into P1 PRs.

## Self-review (plan vs spec P1)

| Spec P1 item | Task |
|--------------|------|
| Home Short/Long cards + blurbs | 7 |
| Incognito mode + Teams | 1, 8 |
| UWB bubble pulse + cooldown/reset | 4, 5, 9 |
| Dark map default | 1, 2 |
| Soft social + 5 m nudge | 6, 8 copy |
| Hidden role labels + show globally | 2, 8 |
| Anonymous tag announce | 3 |
| iOS-only / web gate | 9, 10 |
| eliminate \| convert Teams | 4 (reuse) |
