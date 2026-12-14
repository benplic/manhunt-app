# Incognito Mode P3 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans. Use `composer-2.5` for implementers; read `.superpowers/sdd/composer-contract.md` first.

**Goal:** Ship Incognito P3 — Free-for-all and Assigned Targets hunt structures, full stealth kit (Tripwire, Footprints, Shield, Listen, Walkie-Talkie), Quiet/Full classic map options.

**Architecture:** Extend `roles.hunt_structure` beyond Teams; pulse eligibility and win modules branch by structure. Stealth kit lives in `power_ups` (Incognito-only item ids). Map modes reuse reveal modules with Incognito pack presets.

**Tech Stack:** FastAPI / pure engine / pytest; SwiftUI iOS.

**Spec:** `docs/superpowers/specs/2026-12-13-incognito-mode-design.md` (P3 row)  
**Depends on:** P1+P2 on this branch.

## Global Constraints

- Classic stays QR-only; no UWB in Classic.
- Incognito iOS-only play; web iPhone-required.
- Server authority via `build_view`; Clock + seeded Random; 111,320 m/deg; no coords/tokens in logs.
- New ErrorCodes: server + iOS together.
- No pbxproj Swift file refs.
- No Post-v1 spectacle (role-reveal animation, Blind Lobby vignette, Camera/Smoke/Quiet step).
- FFA/Assigned Targets: eliminate only (no convert).
- Commits authorized (benplic).

## File map

| Path | Responsibility |
|------|----------------|
| `schemas/modules.py` | hunt_structure ffa\|assigned_targets\|teams; map_mode; kit item schemas |
| `presets/incognito.py` | Optional pack variants or overrides |
| `tag_policy.py` / `session.py` | Eligibility by structure; Assigned Targets ring |
| `win.py` | FFA score-on-clock; Assigned Targets last-standing / time tiebreak |
| `power_ups.py` | Tripwire, Footprints, Shield, Listen, Walkie |
| `views.py` | Kit visibility; Blind Lobby nearest-unknown footprints |
| iOS LiveHUD | Kit buttons + copy |

---

### Task 1: Hunt structure enum + FFA pulse eligibility

**Files:** schemas, incognito validation, tag_policy resolve_pulse_target, tests

**Must:**
- Accept `hunt_structure`: `teams` \| `ffa` \| `assigned_targets` (remove P1 422 for ffa/assigned)
- FFA: any other active player is eligible; eliminate only
- Teams path unchanged
- Tests: FFA pulse tags any other player; convert rejected / forced eliminate

```
feat: Incognito FFA hunt structure pulse eligibility
```

---

### Task 2: Assigned Targets ring

**Files:** session/state for `current_target_id`; tag_policy eligibility = current target only; on tag inherit target; tests

**Must:**
- Each player has one current target (ring assignment at start)
- Pulse only tags current target → eliminate; tagger inherits victim's target
- Tests: ring progresses; wrong player in volume → NEEDS_TARGET

```
feat: Incognito Assigned Targets ring tagging
```

---

### Task 3: Win conditions for FFA + Assigned Targets

**Files:** win.py; tests

**Must:**
- Teams: Classic either/time (unchanged)
- Assigned Targets: last standing, or time → most eliminations then survival
- FFA: score-on-clock (most tags); optional last-standing if pack enables (default score-on-clock)

```
feat: Incognito FFA and Assigned Targets win rules
```

---

### Task 4: Shield + Listen kit items

**Files:** power_ups.py; views; tests

**Must:**
- Shield: block one incoming pulse (already Classic-shaped — ensure works for pulse)
- Listen: ~10s count of others in UWB bubble (0/1/2+), no names/direction; private to user
- Incognito kit replaces Classic chase loadout

```
feat: Incognito Shield and Listen stealth items
```

---

### Task 5: Tripwire + Footprints

**Files:** power_ups / new modules; views; tests

**Must:**
- Tripwire: short-lived band; private alert on eligible cross; cap active wires; despawn when owner out; anonymous trip by default
- Footprints: short breadcrumbs (~20–45s); named when not Blind Lobby; nearest unknown when Blind Lobby on; ignore bad accuracy; break on signal loss

```
feat: Incognito Tripwire and Footprints
```

---

### Task 6: Walkie-Talkie (Teams only)

**Files:** power_ups; views; tests

**Must:**
- Teams only, cheap
- Both activate near each other (reciprocal) → permanent name + location share for that game
- Consensual Blind Lobby break
- FFA/Assigned: item unavailable or no-op with clear error

```
feat: Incognito Walkie-Talkie mutual unlock
```

---

### Task 7: Quiet / Full map options

**Files:** presets/schema `map_mode` or reveal module packs; Dark (default) already P1; Quiet = longer interval / shorter display; Full = Classic-style reveals

**Must:**
- Pack setting selects Dark | Quiet classic | Full classic
- Tests for each mode’s reveal behavior

```
feat: Incognito Quiet and Full map modes
```

---

### Task 8: iOS kit chrome + full verification

**Must:** Structure picker; kit UI; map mode; full server/iOS/web suites green.

---

## Self-review vs spec P3

| Spec P3 | Task |
|---------|------|
| FFA + Assigned Targets | 1–3 |
| Tripwire, Footprints, Shield, Listen, Walkie | 4–6 |
| Quiet / Full map | 7 |
| iOS + verify | 8 |
