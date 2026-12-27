# Post-v1 visual polish & motion design

Date: 2026-12-15. Status: **implemented, device audio/haptics pending** — master plan `docs/superpowers/plans/2026-12-15-post-v1-visual-polish.md`. Automated regression (Task 11): 352 ManhuntTests, 0 failures on iPhone 16 Pro / iOS 18.4 simulator.

Informed by Apple Design (interruptible springs, spatial consistency, Reduce Motion, materials-as-hierarchy) and Emil Kowalski design-engineering (animate only when purpose + frequency allow; ease-out; UI under 300 ms; no `scale(0)`; origin-aware popovers). Live hunt motion from `2026-11-13-manhunt-animations-design.md` stays; this work does not rebuild pin glide, zone shrink, tag announce, or ping flash.

## Goal

Make Manhunt’s iOS play path feel like one tactical product: shared motion/craft kit first, then peak moments and Blind Lobby spectacle reuse that kit. Day-to-day is calm and crisp. Cinematic stealth shows up where Incognito earns it (Blind Lobby + role-reveal intensity), without Liquid Glass.

## Decisions (locked with Scott)

| Topic | Decision |
|-------|----------|
| Delivery shape | Approach 1: shared kit → apply to chrome → peaks → Blind Lobby |
| Platform | iOS ships. Web inherits motion *rules* in this doc only; no web implementation in the first plan |
| Mood | Tactical first; cinematic stealth for Blind Lobby / Incognito peaks |
| Materials | **No Liquid Glass** / no translucent system chrome. Solid `HuntColor.ink` / `inkRaised` |
| Live hunt | Keep; tag + ping stay as shipped |
| Flat beats | Start hunt, role-reveal, end get short full-screen peak overlays |
| Navigation | Softened system: NavigationStack + matched elements + sheet springs; no custom phase wipes |
| Modes | Same peak kit/intensity for Classic and Incognito; Blind Lobby spectacle is Incognito-only |
| Breadth | Motion, chrome, type/spacing tidy, light peak audio, awkward copy on those screens |
| Editors | Shared press/sheet tokens only — no editor spectacle |
| Deferred | Camera / Smoke / Quiet step; power-up theatrics; web parity polish |

## Architecture

Everything below is **client-side SwiftUI** unless a peak needs a phase/role signal already on `PlayerView` (no new engine rules for polish).

### Shared kit

| Piece | Responsibility |
|-------|----------------|
| `HuntMotion` | Named springs/easings: default critically damped UI (`response` ~0.22–0.35, damping ~1.0); momentum bounce only for drag/flick; Reduce Motion → opacity cross-fade, no travel |
| `HuntPressStyle` | Keep/extend existing press scale (~0.96), dim, haptic on touch-down |
| `HuntSheet` | Solid raised sheets; spring present/dismiss; dim scrim; interruptible; Reduce Motion cross-fade |
| `HuntStagger` | List/card entrance 30–80 ms non-uniform delays; never blocks interaction |
| `HuntPeakOverlay` | Full-screen peak shell: duration, early tap-through, haptic + optional audio, Reduce Motion path |
| `HuntMatchedNav` | Few shared-element anchors (join code → lobby header; results title handoff). No custom lobby→live wipe |

**Frequency gate (Emil):** no animation on high-frequency chrome (rapid lobby toggles, keyboard). Peaks are rare → allowed delight. Sheets/stagger are occasional → standard motion.

**Apple constraints:** animate from presentation value; enter/exit same path; press feedback on touch-down; `prefers-reduced-motion` and (if ever added later) reduced transparency stay solid anyway because we ship no glass.

### Phased delivery (one design, ordered plans or tasks)

1. **Kit + chrome** — tokens, sheets, stagger, matched nav on sign-in → home → create/join → lobby → results → account; editors get press/sheet only  
2. **Peaks** — start, role-reveal, end (Classic + Incognito)  
3. **Blind Lobby spectacle** — Incognito-only vignette / redaction / enable-join motion  
4. **Web** — document rules only in this spec; implementation later if Scott opens it  

## Peak overlays

Shared rules for start, role-reveal, and end:

- Duration **1.2–2.0 s** (role-reveal toward the long end)
- Enter: opacity + scale from **≥ 0.96** (never `scale(0)`); critically damped / strong ease-out
- Exit: **faster** than enter; same path
- Haptic on the commit frame (medium start/end; stronger role)
- Audio: one short cue if sound is allowed (see Audio); silent when muted / silent switch
- Reduce Motion: cross-fade only; haptic + audio still OK
- Early dismiss: tap-through after ~400 ms once copy is readable
- Does not replace tag/ping overlays; queue/priority rules for live alerts unchanged

### Start hunt

- Full-screen solid ink
- Primary: **HUNT STARTED** (mode-aware string allowed if Classic vs Incognito needs distinct copy)
- Thin signal underline or tick that completes as the overlay exits into live
- No roster parade, no map morph
- Live HUD already under the fade

### Role-reveal (largest peak)

- Full-screen ink; solid role-color edge wash (hider green / seeker red) — not glass
- Large role: **HIDER** / **SEEKER**
- Optional secondary: team label when Teams mode is on; one-line duty hint (“Run. Stay dark.” / “Find them.”) — final strings in implementation plan copy task
- Type settles from slightly above; edge wash expands outward (telegraphs role; no flip-card)
- Fires when roles lock for that player; Blind Lobby does not suppress this personal beat

### End / results handoff

- Full-screen ink; outcome first (**HIDERS WIN** / **SEEKERS WIN** / existing draw copy)
- Short secondary “to results” cue; soft handoff into Results (matched title if cheap)
- Results owns the timeline — overlay does not replay tags

## Blind Lobby spectacle (Incognito-only)

Builds on Incognito design post-v1 notes: darker background, vignette, enable/join animation, redacted marks / tape over names. Behavior (hide names until involved) remains P2; this section is **presentation only**.

| Moment | Look |
|--------|------|
| Enable Blind Lobby (empty lobby) | Short materialize: screen dims toward deeper ink; vignette edges; confirmation copy; selection haptic. No Liquid Glass |
| Join while Blind Lobby on | Roster rows show redacted marks (tape/bar) instead of names; player **count** always visible; stagger in |
| While waiting | Sustained darker lobby chrome + soft vignette; tips stay soft-social; no looping animation that drains battery or triggers vestibular issues |
| Roles lock | Standard role-reveal peak (above); names stay redacted for uninvolved |
| Successful tag involving you | Redaction lifts for involved parties per existing rules — optional short “unmask” cross-fade on that row only |

Reduce Motion: skip vignette travel; keep darker chrome and static redaction marks.

## Chrome & navigation application

Priority surfaces (pain = stacked screens, not live HUD):

- Home mode cards / create-join: stagger + press; solid raised cards
- Lobby roster + sheets: `HuntStagger` + `HuntSheet`
- Results / account: same sheet and type hierarchy
- Matched: join code chip ↔ lobby header; end peak → results title when feasible

Live dock / map: **no redesign**. Reuse `HuntPressStyle` where buttons are custom.

Arena / preset editors: apply `HuntPressStyle` + `HuntSheet` tokens so they do not feel like a second app; no peaks, no stagger theater.

## Visual system tidy (not a rebrand)

- Keep field-manual palette (`Theme.swift`)
- Introduce a small spacing scale (e.g. 4/8/12/16/24) and use it on home/lobby/results first
- Type: tighten large titles (negative tracking), keep body near default; serif wordmark stays
- Empty and error states on polished screens: one clear line + one action; no new illustration system
- **No** Liquid Glass, vibrancy toolbars, or stacked translucent materials

## Audio

- One short cue per peak (start / role / end); optional quieter cue when enabling Blind Lobby
- Respect silent switch and any in-app mute / existing alert settings
- No music bed; no looping lobby ambience in this pass
- Causality: cue fires on the same frame as the haptic commit (Apple multimodal rule)
- Missing asset = silent success path; do not block overlay on load failure

## Copy

Plan includes a short pass only on:

- Peak strings (start / role / end / duty hints)
- Blind Lobby enable + redacted empty states
- Obviously awkward labels on home/lobby/results touched by chrome work

No full app voice rewrite.

## Web (rules only — not implemented here)

When web polish opens later, inherit:

- Same frequency gate and duration bands
- Ease-out / no `ease-in` for UI; no `scale(0)`
- Reduce Motion = cross-fade
- Solid surfaces (no glass requirement)
- No haptics; audio optional and muted by default on web

## Out of scope

- Liquid Glass / `UIBlurEffect` chrome
- Rebuilding Nov 13 live animations (pins, clock, zone shrink, ping)
- Changing tag announcement behavior
- Camera / Smoke / Quiet step; stealth power-up spectacle
- Web implementation; mixed-device policy revisit
- Horizon modes; server/engine rule changes for cosmetics
- Full editor visual redesign

## Testing & acceptance

| Gate | How |
|------|-----|
| Kit springs / Reduce Motion | XCTest on motion helpers and overlay state (duration, early dismiss, reduced path) |
| Peaks fire on phase/role | UI/unit tests with fake store / phase transitions where the tree already tests navigation |
| Blind Lobby redaction UI | Tests that redacted marks show when Blind Lobby on and names hidden |
| Haptics / audio on device | Human gate — cannot verify in simulator (same restraint as Nov 13) |
| No regression to live | Existing live/animation tests stay green; manual smoke on ping + tag |

Acceptance (product): play path feels continuous; start/role/end are unmistakable; Blind Lobby reads anonymous without glass; Classic and Incognito peaks match; live hunt still feels like today’s good HUD.

## Open for Scott on review

- Exact peak strings and duty hints (drafts land in the plan; veto freely)
- Whether end overlay should show winner role color wash (recommendation: **yes**, light edge wash matching winner)
- Asset format for audio (recommendation: short CAF/AVAudio bundled under `ios/Manhunt/Resources/Audio/`)

## References

- `docs/superpowers/specs/2026-11-13-manhunt-animations-design.md`
- `docs/superpowers/specs/2026-12-13-incognito-mode-design.md` (Blind Lobby post-v1 bullets)
- Skills: apple-design, emil-design-eng; process: brainstorming → writing-plans
