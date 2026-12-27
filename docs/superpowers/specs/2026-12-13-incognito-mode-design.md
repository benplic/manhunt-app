# Incognito Mode Design

**Status:** Approved in brainstorming 2026-12-13 (America/New_York).  
**Working title:** Incognito (rename later; string-only).  
**Not** the multi-week horizon Senior Assassin (`docs/superpowers/plans/2026-11-18-horizon-senior-assassin.md`).

## Goal

Add a short-term session mode for stealth play in busy public spaces: UWB pulse
tagging, optional role secrecy, arrive-separately social norms, and a small
trap/intel power-up kit. Classic Manhunt stays QR chase. Architecture stays
“named mode = module composition.”

## Home information architecture

Home offers two top-level cards, then submodes, then that mode’s ruleset packs.

| Card | Blurb (mode select) | Submodes |
|------|---------------------|----------|
| **Short-term games** | One-session games in a park or plaza you draw. | Classic Manhunt · Incognito · Capture the Flag |
| **Long-term games** | Days-or-weeks hunts for a class, club, or friend group. | Senior Assassin · College game |

### Short-term submode blurbs

| Submode | Blurb |
|---------|--------|
| **Classic Manhunt** | Run, hide, and hunt inside a drawn arena. |
| **Incognito** | Blend in and pulse-tag up close — best for crowded areas. |
| **Capture the Flag** | Grab the flag and bring it home. |

### Long-term submode blurbs

| Submode | Blurb |
|---------|--------|
| **Senior Assassin** | Assigned targets across campus — weeks, not minutes. |
| **College game** | Season-long cohort play for a school or club. |

**Arenas / maps** carry over across short-term submodes.  
**Ruleset packs** are mode-scoped and do **not** carry across submodes.

Until CTF / long-term horizons open: show CTF and the long-term card as
**Coming soon** (or hide CTF). Ship Short-term → Classic + Incognito first.

## What Incognito is

- Short-term **mode id** `incognito` (working title).
- **Same session substrate as Classic** — join codes, host, phases
  (`lobby` → `head_start` → `active` → `ended`, plus `paused`), one server tick,
  `build_view`, crash recovery. Classic and Incognito are **not** two engines.
- **Different game contract** — not a reskinned park chase. Incognito has its
  own preset table (`server/app/presets/incognito.py`), not
  `deepcopy(CLASSIC_MODULES)`. Crowd cover, pulse tagging, dark map, earned
  intel, private tag announces, and stealth kit are first-class; Classic chase
  tools (taunt, periodic reveals, team GPS radar, zone shrink as sport) stay
  Classic-only unless explicitly earned in Incognito (walkie, blown cover, kit).
- Playable **iOS only** in v1 (UWB). Web lists the mode with **iPhone required**;
  no web play client and no GPS-fallback pulse in v1.

## Hunt structures

Pack field (editable on create-ruleset and in pregame lobby, like Classic):

| Structure | Meaning |
|-----------|---------|
| **Teams** | Classic hider / seeker under the hood; secrecy makes seekers feel like unmarked agents. |
| **Free for all** | Any active player may pulse-tag any other; score-on-clock. |
| **Assigned Targets** | Ring: tag your current target → they are out; you inherit their target. |

## Packs vs lobby vs Blind Lobby

- Hunt structure and **almost all** Incognito settings live **inside ruleset
  packs**. Host can edit them on the create-ruleset screen and in the **pregame
  lobby**, same pattern as Classic.
- **Blind Lobby** is the exception: enable **only while the lobby is empty**.
  Empty-lobby prompt: “Want a more anonymous experience? Turn on Blind Lobby
  now before anyone joins.” Prompt goes away after the first joiner. Not a free
  mid-lobby pack flip after people have joined.

## Pulse tagging (UWB)

Classic `tag_policy.method` stays **`qr`**. Incognito uses **UWB pulse** only.

| Rule | Detail |
|------|--------|
| Volume | Pack: **Bubble** or **Cone** |
| Cap | **One player per pulse** (nearest eligible in the volume) |
| Cooldown | Host-set between pulses |
| Success | **Successful tag resets cooldown** (rewards planned shots) |
| Authority | Server validates ranging evidence + **GPS pairing** sanity (Incognito re-enables pairing checks for pulse claims; Classic QR remains code-as-proximity and does not restore UWB). Clients never decide tags alone. |
| Miss | No eligible player in volume → `NEEDS_TARGET` (client copy: “No target”). |
| Scope | Stealth kit: longer range; **1–2 s hold + haptic**; cone freezes aim; bubble cancels if mover too far during windup. Interrupt on background / blown cover / being tagged. |

### Eligibility (Teams)

- Default: opposing role only.
- **Friendly fire** host toggle.
- **Enemy always prioritized** over teammate in the same pulse volume (cannot
  probe “are they on my team?” by pulsing).
- Friendly fire **on**: teammate tagged only if **no eligible enemy** is in the
  volume.
- Friendly fire **off**: teammate-only volume → fail with **`no target`** (no
  ally tell).

### Eligibility (Assigned Targets / FFA)

- Assigned Targets: only **current target**.
- FFA: any other active player.

### Tag result

| Structure | Result |
|-----------|--------|
| Teams | Pack: **`eliminate`** \| **`convert`** (same semantics as Classic). |
| FFA / Assigned Targets | **Eliminate only**. |

### Tag announcements (Incognito-wide)

- The **two involved** players see names / who tagged whom.
- **Uninvolved** players get an anonymous signal that a tag happened somewhere —
  **no names**.
- Independent of Blind Lobby / role-reveal settings.
- Classic’s named full-screen announce is **unchanged**.

## Blown cover (no-run)

Not elimination. Timed exact pin effect `blown_cover` when movement is trusted.

| Guard | Rule |
|-------|------|
| Accuracy | Only count speed when accuracy is **good** (stricter than the 30 m display-only cutoff). |
| Duration | Sustained over-threshold for a host-tunable window (not a single spike). |
| Speed presets | Four pack presets: **Speedwalk** \| **Jog** \| **Run** \| **Never** — Basic / Informed copy like other rule rows. |
| Penalty | Timed exact pin to everyone; recoverable. |
| Default | Blown cover **on** for Incognito packs (preset choice, not raw m/s). |

## Role secrecy (Teams)

| Setting | Default / behavior |
|---------|-------------------|
| Public role labels | **Hidden** by default; you always know your own role. |
| **Show roles globally** | Host setting (pack + lobby). |
| **Teammates know teams** | Teams-only: same-role visibility without public reveal. |
| FFA / Assigned Targets | No roles; N/A except Blind Lobby names. |

## Blind Lobby

- Empty lobby only (see above).
- Always show **player count**.
- When on: **overrides** name/role display — **never show names until a
  successful tag** involves you (and Walkie-Talkie mutual unlock, below).
- Uninvolved players still never get names from tag announces.

**Post-v1 spectacle (not first implementation):** darker background, vignette,
enable/join animation, redacted marks / tape over names.

## Lobby arrive-separately

- Default **soft social** copy/tips (join from home, don’t congregate, don’t
  share outfits).
- **~5 m** soft stigma: private honor nudge only — “You may be too close to
  someone...” — no penalty, no naming who.

## Map / reveal

Incognito hunts are **dark-map only**: floor plan + self for orientation; no
periodic fuzzy/precise hunt pins. Intel from kit, blown cover, Walkie, and other
earned reveals. Hosts who want the Classic periodic reveal board create a **Classic**
game, not an Incognito map-mode toggle.

## Stealth power-up kit

Incognito **replaces** Classic chase loadouts. Classic items stay Classic-only.

| Item | Notes |
|------|--------|
| **Scope** | Longer UWB range + windup (see pulse). |
| **Tripwire** | Short-lived band; private alert on eligible cross; cap active wires; despawn when owner is out; anonymous trip by default. |
| **Footprints** | Short breadcrumbs (~20–45 s). Named target when not Blind Lobby; **nearest unknown** when Blind Lobby is on. Ignore bad accuracy; break on signal loss. |
| **Shield** | Block one incoming pulse. |
| **Listen** | ~10 s: count of others in UWB bubble (0/1/2+), no names/direction. |
| **Walkie-Talkie** | **Teams only**, cheap. Both activate near each other (**reciprocal**) → permanent name + location share for that game. Consensual Blind Lobby break. |

**Deferred kit:** Camera (tripwire upgrade), Smoke, Quiet step.

**Points:** Reuse Classic points module with Incognito pack tuning so Dark-map
intel is not free (survival + successful pulses; avoid Listen farming).

## Win conditions

Host still sets minutes. Per structure:

| Structure | End |
|-----------|-----|
| Teams | Classic **either / time**. |
| Assigned Targets | Last standing, or time → most eliminations then survival. Ring on tag. |
| Free for all | Score-on-clock (most tags); optional last-standing if pack enables it. |

## Implementation approach

**Approach 1 (chosen):** New preset/mode id + thin modules. Home
Long-term / Short-term cards. Do **not** bolt Incognito into Classic-only
toggles. Do **not** build a second tick engine (reserve that for long-term
seasons).

UWB / Nearby Interaction returns **only for Incognito**. Classic stays QR.
Playtest-2 removal (`docs/superpowers/plans/2026-11-18-playtest-2-fixes.md`)
must not be silently reversed for Classic.

## Phasing

| Phase | Ships |
|-------|--------|
| **P1** | Home Short-term / Long-term cards + blurbs; Incognito mode + Teams; UWB **bubble** pulse + cooldown/reset-on-hit; Dark map default; soft social lobby + 5 m nudge; hidden role labels + show-roles-globally; anonymous tag announce for uninvolved; iOS-only play gate; eliminate\|convert for Teams. |
| **P2** | Cone + Scope windup; blown cover presets; Blind Lobby **behavior** (plain UI); teammate-knows-teams; friendly fire + enemy priority + `no target`. |
| **P3** | Free for all + Assigned Targets; full stealth kit (Tripwire, Footprints, Shield, Listen, Walkie-Talkie). |
| **Post-v1** | Role-reveal animation; Blind Lobby spectacle; Camera / Smoke / Quiet step; web / mixed-device policy revisit. |

## Out of scope (first implementation plan = P1)

- CTF, Senior Assassin, College game gameplay
- Web Incognito play / GPS-fallback pulse
- Blind Lobby spectacle and role-reveal animation
- Cone, Scope, blown cover, FFA, Assigned Targets, stealth kit (P2/P3)
- Restoring UWB into Classic

## Engine / view constraints (standing)

- Server is the only rules engine; outbound state through `build_view`.
- Engine time: `Clock`. Engine randomness: `random.Random(seed)`.
- Distances: 111,320 m per degree.
- No secrets, coordinates, or tokens in logs.
- New `ErrorCode` values land in server + iOS together.
- iOS files via synchronized folders; do not add pbxproj file refs for new
  Swift sources unless a build setting task requires it.

## Open naming

Product may rename “Incognito” and the app later. Design and plans use the
working title until Scott picks final strings.
