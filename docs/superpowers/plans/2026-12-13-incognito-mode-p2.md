# Incognito Mode P2 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking. Use `composer-2.5` for implementers; read `.superpowers/sdd/composer-contract.md` first.

**Goal:** Ship Incognito P2 — cone volume + Scope windup, blown-cover speed presets, Blind Lobby behavior (plain UI), teammate-knows-teams, friendly fire with enemy priority and `NEEDS_TARGET` ally-only bubbles.

**Architecture:** Extend existing Incognito modules (`tag_policy`, roles, views, pulse claim) rather than a second engine. Cone filters candidates by heading; Scope is a power-up that lengthens UWB range with a short hold; blown cover is a timed exact-pin effect; Blind Lobby is an empty-lobby-only host toggle that redacts names until involvement.

**Tech Stack:** FastAPI / pure engine / pytest; SwiftUI iOS; existing `PlayerView` + WS events.

**Spec:** `docs/superpowers/specs/2026-12-13-incognito-mode-design.md` (P2 row)  
**Depends on:** P1 on branch `cursor/incognito-mode-p1-2a9d` (preset, bubble pulse, Dark, secrecy, UWB relay, timeline redaction).

## Global Constraints

- Classic stays QR-only; do not restore UWB into Classic.
- Incognito play remains iOS-only; web stays iPhone-required.
- Server is the only rules engine; outbound state through `build_view`.
- Engine: `Clock` + `random.Random(seed)`; distances 111,320 m/degree; no coords/tokens in logs.
- New `ErrorCode` values land in `server/app/errors.py` and `ios/Manhunt/Domain/ErrorCode.swift` together.
- iOS sources via synchronized folders; do not add Swift file refs to `project.pbxproj`.
- Do not implement P3 (FFA, Assigned Targets, Tripwire/Footprints/Shield/Listen/Walkie full kit beyond Scope) or Post-v1 spectacle.
- Working title remains **Incognito**.
- Commits authorized for this SDD run (benplic identity only).

## File map (P2)

| Path | Responsibility |
|------|----------------|
| `server/app/schemas/modules.py` | `volume` bubble\|cone; friendly_fire; teammates_know_teams; blown_cover; blind_lobby; Scope power-up fields |
| `server/app/presets/incognito.py` | P2 defaults (blown cover on; Blind Lobby off; friendly_fire off; teammates_know_teams true) |
| `server/app/engine/modules/tag_policy.py` | Cone filter; friendly-fire priority; Scope radius override |
| `server/app/engine/modules/blown_cover.py` (new) | Speed preset → timed exact pin |
| `server/app/engine/modules/power_ups.py` | Scope item (Incognito kit stub: Scope only in P2) |
| `server/app/engine/views.py` | Blind Lobby name redaction; teammate role visibility; blown_cover in effects |
| `server/app/games/service.py` + lobby routes | Blind Lobby empty-lobby-only toggle |
| `ios/...` | Cone aim UI; Scope hold; Blind Lobby toggle; copy |

---

### Task 1: Friendly fire + enemy priority + ally-only NEEDS_TARGET

**Files:**
- Modify: `server/app/schemas/modules.py` (`tag_policy.friendly_fire: bool`, default false)
- Modify: `server/app/presets/incognito.py`
- Modify: `server/app/engine/modules/tag_policy.py` (`resolve_pulse_target`)
- Test: `server/tests/engine/test_pulse_friendly_fire.py`

**Interfaces:**
- Consumes: `claim_pulse` / `resolve_pulse_target` from P1
- Produces: In a mixed volume, always prefer eligible enemy over teammate. Friendly fire off + teammate-only volume → `NEEDS_TARGET` (no ally tell). Friendly fire on + no enemy → may tag teammate.

- [ ] **Step 1: Failing tests** — enemy preferred when both in bubble; teammate-only + FF off → NEEDS_TARGET; FF on tags teammate when alone in bubble
- [ ] **Step 2: RED**
- [ ] **Step 3: Implement priority in resolve_pulse_target**
- [ ] **Step 4: GREEN + full server pytest + ruff; commit**

```
feat: Incognito pulse friendly-fire priority and ally NEEDS_TARGET
```

---

### Task 2: Teammate-knows-teams (role visibility)

**Files:**
- Modify: `server/app/schemas/modules.py` (`roles.teammates_know_teams: bool`)
- Modify: `server/app/presets/incognito.py` (default true for Teams)
- Modify: `server/app/engine/views.py` (`_hide_other_role` / `_player_row`)
- Test: `server/tests/engine/test_incognito_teammate_roles.py`

**Interfaces:**
- When `show_roles_globally` false and `teammates_know_teams` true: same-role teammates see each other's role; opposing role still null.
- When both false: all other roles null (P1 behavior).

- [ ] **Step 1–4:** TDD; commit `feat: Incognito teammates_know_teams role visibility`

---

### Task 3: Cone volume filter

**Files:**
- Modify: `server/app/schemas/modules.py` — `tag_policy.volume` enum `bubble` \| `cone`; `cone_half_angle_deg` (default 30)
- Modify: `server/app/presets/incognito.py` (default still bubble)
- Modify: `server/app/engine/modules/tag_policy.py` — when volume cone, require claim `heading_deg` and candidate bearing within half-angle
- Modify: `TagClaim.heading_deg` already exists (P1 ignored it)
- Test: `server/tests/engine/test_pulse_cone.py`

**Interfaces:**
- Cone uses seeker heading + geo bearing to candidate; outside angle → not eligible (same as out of bubble for NEEDS_TARGET if none remain).
- Bubble path unchanged.

- [ ] **Step 1–4:** TDD; commit `feat: Incognito cone pulse volume`

---

### Task 4: Scope windup power-up (P2 only kit item)

**Files:**
- Modify: `server/app/engine/modules/power_ups.py` — enable Scope for Incognito when pack allows; longer `radius_m` while active
- Modify: `server/app/presets/incognito.py` — power_ups enabled with Scope only (no Classic chase items)
- Modify: pulse path — if seeker has active Scope effect, use Scope radius; windup: client holds 1–2 s (server validates `windup_started_at` or accept claim only after effect armed)
- Test: `server/tests/engine/test_scope_pulse.py`
- iOS: Scope hold UI + haptic on LiveHUD (match Apple press feedback; interrupt on background)

**Minimal server contract (prefer):**
- Scope effect on seeker → `effective_pulse_radius_m` from module settings (`scope_radius_m`, default 8)
- Claim includes optional `windup_s`; reject if Scope active and windup < 1.0 s (`WINDUP_INCOMPLETE` or reuse VALIDATION)
- Bubble cancel if mover too far during windup is client-side cancel; server still checks range at claim time

- [ ] **Step 1–4:** TDD server first; iOS hold control; commit `feat: Incognito Scope windup for longer pulse`

---

### Task 5: Blown cover module

**Files:**
- Create: `server/app/engine/modules/blown_cover.py`
- Register in `MODULE_TYPES`
- Modify: `server/app/schemas/modules.py` — presets `speedwalk` \| `jog` \| `run` \| `never`; duration window; pin duration
- Modify: `server/app/presets/incognito.py` — blown cover **on**, default preset `run`
- Modify: `views.py` — exact pin when effect `blown_cover` active (like oob_revealed / taunt)
- Test: `server/tests/engine/test_blown_cover.py`

**Rules (spec):**
- Only count speed when accuracy good (stricter than 30 m — use e.g. 15 m or existing tighter constant; document)
- Sustained over-threshold for host-tunable window (not single spike)
- Timed exact pin to everyone; recoverable
- `never` disables

- [ ] **Step 1–4:** TDD; commit `feat: Incognito blown-cover speed pin`

---

### Task 6: Blind Lobby behavior (plain UI)

**Files:**
- Schema + session flag `blind_lobby: bool` (pack field OR lobby-only setting — spec: enable only while lobby empty)
- `GameService` / lobby edit: reject enabling Blind Lobby after first joiner; empty-lobby prompt copy
- `build_view`: when Blind Lobby on, redact other players' display names until a successful tag involves the viewer (and later Walkie — P3). Always show player count.
- Uninvolved tag announces stay anonymous (already P1)
- iOS: empty-lobby toggle + plain redacted labels (no spectacle)
- Test: `server/tests/engine/test_blind_lobby.py` + API empty-lobby gate test

**Copy:** “Want a more anonymous experience? Turn on Blind Lobby now before anyone joins.”

- [ ] **Step 1–4:** TDD; commit `feat: Incognito Blind Lobby name redaction`

---

### Task 7: iOS P2 chrome + verification

**Files:** Lobby/create controls for FF, teammates_know_teams, volume, blown cover, Blind Lobby; cone aim if volume cone; Scope button
**Tests:** focused iOS + `cd server && pytest -q && ruff check .` + `cd web && npm test && npm run build`

- [ ] Full verification; commit only if fixes needed
- [ ] Do not mark human park playtest done

---

## P3 (not this plan)

FFA, Assigned Targets, full stealth kit (Tripwire, Footprints, Shield, Listen, Walkie-Talkie), Quiet/Full map options.

## Self-review (plan vs spec P2)

| Spec P2 item | Task |
|--------------|------|
| Cone + Scope windup | 3, 4 |
| Blown cover presets | 5 |
| Blind Lobby behavior (plain UI) | 6 |
| Teammate-knows-teams | 2 |
| Friendly fire + enemy priority + no target | 1 |
| iOS controls + verify | 7 |
