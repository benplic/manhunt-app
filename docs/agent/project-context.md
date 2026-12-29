# Manhunt project context

Working picture of the product for agents. Read this file, then `docs/agent/agent-learnings.md`, before planning, editing, or asking Scott a question.

This file is not a second roadmap. It records what the running tree is, which older docs have drifted, and product facts Scott states in chat that are not written down anywhere else.

## How to keep it true

- If code and this file disagree, trust the code, then fix this file in the same change.
- If Scott states a product fact in chat and it is not already in the repo, append it under [Heard in conversation](#heard-in-conversation) before the turn ends. Date it in America/New_York. Do not put testing or programming lessons there.
- Do not copy secrets, coordinates, tokens, or trail payloads into this file.
- Do not mark a benchmark done here. Done-ness lives only in `docs/superpowers/plans/2026-11-09-remaining-benchmarks.md`.

## What the product is

Manhunt is a real-world game for friends. Hiders run, seekers hunt, inside a park the host draws. Phones report location. A FastAPI server decides every outcome. Clients render a per-player view. They do not decide tags, wins, or zone penalties.

Audience is friends first. Ranked play with strangers is last on the horizon and is not open.

Playable clients today:

- `ios/` — SwiftUI app. Home sideload (Debug, server URL on the sign-in screen) and a Release build whose API origin is compiled in (`https://manhunt.pivotlattice.app`).
- `web/` — Vite + React client for friends who cannot sideload. Hosted on Cloudflare Pages (`https://manhunt-app.pages.dev`). It is a play client, not an arena or preset editor.
- `server/` — authoritative game server. Home host is Docker Compose plus a Cloudflare Tunnel. Azure Bicep exists and is not a finished human deploy.

Privacy, terms, support, and about pages stay on GitHub Pages (`docs/legal/privacy` → `benplic.github.io/manhunt-app`). Do not host the game there. App Store Support URL is `/support/`. Marketing URL is `/about/`.

## Architecture

```
iOS (SwiftUI)  ─┐
                ├─ REST + one WebSocket per player ─► FastAPI
Web (React)    ─┘                                      │
                                                       ├─ GameSession in memory, 1s tick
                                                       ├─ build_view() filters what that player may see
                                                       └─ Postgres: accounts, arenas, games, event log
```

Three rules sit under that picture:

1. The server is the only rules engine. iOS `FakeGameService` and web helpers may grey out a button or reject an obvious client mistake. They must not become a second engine that can disagree with the server.
2. Every outbound game state goes through `server/app/engine/views.py::build_view`. There is no "send the session" path.
3. `server/app/engine/` is pure. It does not import FastAPI, asyncio, or the database. Time comes from `Clock`. Randomness comes from `random.Random(seed)` on the session. `datetime.now()` and the global `random` module stay outside the engine (`realtime/clock.py`, auth, purge, join-code generation).

A game is a composition of rule modules (`server/app/engine/modules/`). `GameSession` builds one instance per preset entry. An unknown module id is skipped (`cls is None: continue`). A typo in a preset silently drops that rule. Do not add a module id that is not in `MODULE_TYPES`.

Phases: `lobby` → `head_start` → `active` → `ended`. `paused` is reachable from `head_start` or `active`. Pause freezes `game_elapsed_s`. Signal-loss still ticks during pause, on the injected clock, because going dark is safety. While a seeker spawn lock holds the head-start clock, `head_start`, `zone_policy`, and `signal_loss` still tick, and win is still checked.

Timers that are rules count **game seconds**. Wall-clock silence uses `clock.now()`, which tests replace with `FakeClock`.

## Visibility (the anti-cheat boundary)

`build_view` is the filter. Seekers must not receive a hider's precise fix except where a rule below says so.

Who sees a location after the lobby (lobby locations are omitted):

- You always see yourself exactly.
- Same role sees teammates exactly. Unassigned players are not teammates.
- `signal_lost`: last precise fix goes to everyone, `kind: "last_known"`. Safety overrides the hunt.
- A seeker with `oob_revealed` is shown exactly to every player until they are back inside. A hider who is out of bounds is not revealed this way. Hiders are on the auto-tag path.
- A hider with radar active sees seeker fixes exactly, for that hider only.
- A hider who is taunting is shown exactly until the taunt window ends.
- After `ended`, last fixes are shown. A player still `signal_lost` stays `last_known`.

Also true of the current view, and easy to "clean up" into a bug:

- `is_decoy` never appears in the serialized view. `tests/engine/test_views.py` asserts the string is absent. Decoy pins ride in `reveals` without a decoy flag.
- Jammer and taunt are not public attributed effects. Public timed effects are `shield` and `lockdown` only. Radar and tracker stay on `you.effects`.
- `points` and `points_earned` are currently on every player row, not only on `you`. The Nov 9 contract snippet is older. Do not move them unless a task says so.
- `converted_from_hider` is on every player row so a hider can pick a Rescue target.
- `avatar_url` is always null. Photo upload is not shipped.
- Safe zones are stripped from `arena` in the view while lockdown has turned them off.
- Demo payload is omitted when the viewer is not allowed to see controls. Demo routes stay off when `MANHUNT_ENV` is `azure` or `prod` unless explicitly overridden.

Readings with `accuracy_m > 30` (`ACCURACY_CUTOFF_M`) are for display only. Zone, tag, reveal, points, and head-start decisions ignore them. The web client uses the same cutoff.

## Geometry

Distances use a flat projection: **111,320 meters per degree**, longitude scaled by `cos(lat0)`. Not haversine. The Swift geometry test expects 111.32 m; haversine yields 111.19 m.

Polygon containment includes the boundary (`Shapely.covers`). There is no PostGIS in this version. Arena geometry is JSON and is checked in memory.

Arena limits enforced with the validator: 3 to 100 vertices, at most 30 zones, latitude in [-90, 90], longitude in [-180, 180], circle radius 2 to 500 m. Other zones must lie inside the play area. Self-intersection is rejected. Games store snapshots of the arena and preset at creation.

Out of bounds is role-specific. A player is confidently outside only when the distance past the boundary is greater than `accuracy_m + margin` (margin default 5 m) and accuracy is within the 30 m cutoff. Hiders: warning, then countdown (default 15 s), then `auto_tag` (eliminated). Seekers: exact pin to everyone while outside, not auto-tagged. The warning still tells them to return.

### Multi-floor (`floors` module)

Arenas may list `floors` (id, name, optional georeferenced overlay, landmarks). `default_floor_id` picks the map default. Players report `floor_id` on WebSocket `location` updates; iOS offers a lobby picker and live map control when the arena lists floors.

Preset module `floors` defaults with `enforced: false` (Classic and Incognito). Hosts can toggle **Enforce floors** in the preset editor. When `enforced` is **false**, floor is map-only: no wrong-floor penalty, and pulse/tag may cross floors. When `enforced` is **true**, leaving the hunt’s floor ids (or staying unknown past `unknown_grace_s` after active play starts) mirrors out-of-bounds: `floor_phase` warning → countdown (`wrong_floor_countdown`, default 15 s) → hider `eliminated` with `wrong_floor` event / seeker `wrong_floor_revealed` exact pin. `FloorsModule.check_tag` returns `NEEDS_TARGET` when seeker and hider floors differ (pulse and tag paths).

The view exposes each player’s `floor_id` only when the viewer would see that player’s map pin. `you` includes `floor` `{ phase, remaining_s }` for wrong-floor HUD. Seeker pins use `wrong_floor_revealed` like `oob_revealed`.

**MERC42 demo:** sample mall arena (Queens Center–inspired) ships one floor (`L1`) with custom overlay asset `hide42_l1` (`GET /static/demo/hide42_l1.png`, bounds on the floor record) and store/orientation landmarks. The sample Incognito preset overrides `floors.enforced: true` so the mall demo exercises wrong-floor policy; add more `floors[]` entries when a host builds a multi-level mall arena.

## Tags, win, and names

Tag method in the classic preset is `qr`. The scanned token is the proximity check (signature, expiry, game, role, active status). Classic `check_tag` does not consult GPS distance; `pairing_m` stays in the snapshot for old clients. The hider token rotates about every 30 seconds. Ultra Wideband was removed from Classic on 2026-11-18 (playtest 2). Do not put it back on Classic.

Incognito uses `uwb_pulse`, bubble only. The server tags the nearest active hider whose finite `peer_range_m` is at most `radius_m`, whose recorded fixes are within `pairing_m` at accuracy ≤ 30 m, and who would pass a dry `check_tag` (not in a safe zone, not shielded, and the other vetoes). A nearer protected hider is skipped. Cone heading is ignored. A rejected in-bubble attempt sets `PlayerState.pulse_ready_at_s`; a hit clears it. Nobody taggable inside the radius is `NEEDS_TARGET` and does not start that timer.

`WinModule` treats only `status == "eliminated"` as caught. `signal_lost` is still in the game. Seekers do not win because a hider went dark. The signal-loss module can eliminate a hider later, only when its `penalty` setting is `eliminate` and `penalty_after` has elapsed. Classic default penalty is `none`. An API host that still counts `signal_lost` as a tag ends the hunt early with "All hiders were tagged." The web README calls that out. Confirm the deployed server before blaming a client.

Classic role assignment is `seeker_count` (default 1, range 1 to `MAX_GAME_PLAYERS`, now 40). `GameSession.assign_roles_random` takes a seeker count. `assign_hiders_random` exists only to replay inputs logged before that change. The Nov 9 roadmap still says `hider_count`. The code is the contract.

Start requires both a hider and a seeker (`NEED_BOTH_ROLES`). Player cap is 40 (`GAME_FULL`), from `server/app/limits.py::MAX_GAME_PLAYERS`.

Join codes are 6 characters from `ABCDEFGHJKMNPQRSTUVWXYZ23456789` (no I, L, O, 0, 1), shared by `server/app/games/join_code.py`, `ios/Manhunt/Domain/JoinCode.swift`, and `web/src/api/joinCode.ts`. Reserved sample lobbies: `PARK42` (Classic park demo) and `MERC42` (Incognito mall demo). A live join code is unique; it may be reused after the game is `ended` or `abandoned`. The eleventh join from one user inside a minute is `RATE_LIMITED`.

Dev Play identity is the install id plus a server-issued `device_secret` returned on the first successful `/v1/auth/dev`. A later tap without that secret is `FORBIDDEN`. `MANHUNT_NAME_SIGN_IN` is ignored: a display name is public on the roster.

Display name: trimmed, collapsed whitespace, 1 to 40 characters. The blocklist tokens in `server/app/auth/names.py` and `ios/Manhunt/Domain/DisplayNameRules.swift` must match. The server returns `NAME_BLOCKED`. The sign-in field starts empty. `Casey` is a test fixture name, not a product default. Do not prefill it.

Age under 13 is `TOO_YOUNG` on the server and both clients. Required for external beta, not only for an App Store rating.

Error codes are the `ErrorCode` enum in `server/app/errors.py`, mirrored case-for-case in `ios/Manhunt/Domain/ErrorCode.swift`. Add a code in both places in the same change. The HTTP body is `{"error":{"code","message","details"}}`. The Nov 9 roadmap list is missing codes that shipped later (`DISPLAY_NAME_TAKEN`, `REMATCH_NOT_READY`, `TOO_YOUNG`, `NAME_BLOCKED`).

## Clients

### iOS

`AppStore` is `@MainActor` and `@Observable`. Socket callbacks hop back to the main actor. `ArenaEditorModel` is `@Observable` and is **not** `@MainActor`. `GameRulesTests` call it from a nonisolated context. Putting it on the main actor breaks those tests.

Screens: `signedOut`, `home`, `createGame`, `lobby`, `live`, `results`, `arenaEditor`, `preset`.

iOS 18, Swift 5, no Swift packages. Sources under `ios/Manhunt/` and `ios/ManhuntTests/` are synchronized folders. Add a file by putting it in the folder. Do not add file references to `project.pbxproj`. Edit that file only for a build setting a task names.

The app never requests Always location. When In Use, precise location, during a game. Background updates use the location background mode.

Debug shows Server URL and may allow local and arbitrary HTTP so a tunnel-less LAN host works. Release hides Server URL, bakes `MANHUNT_API_BASE_URL`, and does not allow arbitrary loads. Home key (`MANHUNT_DEV_AUTH_SECRET`) is stored in the Keychain for Debug home hosts. Release sign-in is Sign in with Apple. Declared Age Range is requested on iOS 26+ when the SDK provides it.

### Web

Thin React UI over the same REST and WebSocket `PlayerView`. Live map is Leaflet. QR scan uses `html5-qrcode` because iOS Safari has no `BarcodeDetector`.

Create posts a fresh 400 m circle arena and a **classic** game only (`preset_id: classic`, QR tag). Incognito (`uwb_pulse`) is listed on Home with **iPhone required** and has no web play client in P1. There is no web arena editor and no demo panel. No Sign in with Apple, push, flashlight, haptics, background GPS, or UWB pulse.

Location is watched only while the tab is visible. Safari can suspend GPS when the screen locks. The client heartbeats a steady fix and ignores a teleport jump. The fake arena-center position used for desk testing is off in production builds.

Access and refresh tokens still live in `localStorage` so a reload can stay signed in. The party home key lives in `sessionStorage` and is gone when the tab closes. XSS can still read tokens. Do not copy the web storage choice into iOS.

`MANHUNT_CORS_ORIGINS` on the API must include the Pages origin or the browser client cannot call the host.

## Server shape

| Area | Path | Job |
|---|---|---|
| Composition root | `server/app/main.py` | App, lifespan, crash recovery, routes |
| Settings | `server/app/config.py` | Env, startup guards |
| Engine | `server/app/engine/` | Pure rules, views, QR, recovery |
| Modules | `server/app/engine/modules/` | roles, head_start, reveal_fuzzy, tag_policy, zone_policy, **floors**, zone_shrink, signal_loss, win, effects, points, power_ups, hot_cold |
| HTTP games | `server/app/games/` | Create, join, roles, tags, host actions |
| Realtime | `server/app/realtime/` | WebSocket, tick loop, fan-out |
| Auth | `server/app/auth/` | Dev sign-in, Apple stub, tokens, account delete |
| Demo | `server/app/demo/` | `PARK42` (Classic) and `MERC42` (Incognito) sample lobbies, bots, and host controls |

Startup refuses to boot when:

- `MANHUNT_DEV_AUTH` is true and `MANHUNT_ENV` is `azure` or `prod`.
- `MANHUNT_ENV` is `home`, `azure`, or `prod` and a signing key, the trail key, or the database URL is still a known default, or the home key is shorter than 16 characters while dev auth is on.

Demo controls default on for `local`, `test`, and `home`, and off for `azure` and `prod`.

Crash recovery replays logged inputs through the deterministic engine (seed + logged clock). `test_restart_rebuilds_mid_game_phase_roles_points_and_locations` is the gate. Do not treat a shared Azure environment as shippable on scale-to-zero until a human has done the 2.0 deploy checks. Bicep still has `minReplicas: 0`.

Precise location in the event log is field-encrypted. Trail retention default is 7 days. A trail read writes an audit row. Logs never contain coordinates or tokens.

WebSocket: client sends `hello` (token, optional `last_seq`) then `location` and `ping`. Server sends `welcome`, a full `view`, then non-sensitive `event`s with `seq` greater than `last_seq`. Sensitive events are not replayed on that catch-up. Close codes: 4401 unauthorized, 4403 not a member, 4404 no game, 4429 rate limited.

## What is already in the tree

Phase 0 and the Phase 1 engine are in the tree. Do not rebuild them.

Also present, and not a reason to re-implement: home-host runbook, refresh tokens, trail encryption and purge, crash recovery, host undo/remove, hot/cold, points, power-ups (the original eight plus Rescue, Create safe, Move safe, Shrink now), module schemas, saved presets, invite link, results timeline, zone shrink, demo lobby, account deletion, age gate, web friend client.

**Incognito P1** (in progress on branch work): built-in preset `incognito`, UWB bubble pulse on iOS only, Classic stays **QR-only** (no UWB on Classic). Spec and task plan: `docs/superpowers/specs/2026-12-13-incognito-mode-design.md`, `docs/superpowers/plans/2026-12-13-incognito-mode-p1.md`.

The design spec (`docs/superpowers/specs/2026-11-08-manhunt-app-design.md`) and the roadmap contracts (`docs/superpowers/plans/2026-11-09-manhunt-roadmap.md`) describe the v1 intent. Where they still mention UWB, PostGIS, `hider_count`, or a shorter `ErrorCode` list, the code has moved. Do not "restore" the older contract.

Plan frontmatter can be stale. The 2026-11-20 web friend-parity plan still shows tasks pending in its YAML. That YAML is not the gap list. Read the code and the remaining-benchmarks file.

## What is still open

Source of truth: `docs/superpowers/plans/2026-11-09-remaining-benchmarks.md`, Open section, as read on 2026-11-23. Re-read it. This paragraph goes stale when that file changes.

Human gates, still open until a person does them:

- 1.24 cellular tunnel health check and a sideloaded Debug sign-in.
- MVP park playtest (join, head start, reveal, hider out-of-bounds elimination, seeker out-of-bounds pin, QR tag, going-dark alert).
- 2.0 Azure: reviewers, first `workflow_dispatch`, self-ping on real Container Apps.
- 2.1 Sign in with Apple, after the paid team is on `app.manhunt.ios`.
- 2.8 A phone actually receives the APNs "game starting" and invite pushes.
- 2.9 App Insights resource visible in the portal after a human deploy.
- 5.6 TestFlight upload by a human with the signing credentials.

Horizon, in this order. Closed until Scott opens one. On 2026-11-23 he said not to open one to fill the gap:

1. Capture the flag
2. Senior assassin
3. Long-distance persistent games
4. Ranked / public lobbies

## Which document to open

| Question | Open |
|---|---|
| Is this bullet done? | `docs/superpowers/plans/2026-11-09-remaining-benchmarks.md` |
| What did we intend to build, and in what order? | `docs/superpowers/plans/2026-11-09-manhunt-roadmap.md` |
| Incognito mode (P1 scope, iOS play, web gate) | `docs/superpowers/specs/2026-12-13-incognito-mode-design.md` |
| Incognito P1 implementation tasks | `docs/superpowers/plans/2026-12-13-incognito-mode-p1.md` |
| Original product rules | `docs/superpowers/specs/2026-11-08-manhunt-app-design.md` |
| How do I run a home game? | `README.md` |
| How does the browser client differ? | `web/README.md` |
| What must every agent obey? | `AGENTS.md`, then this file and `docs/agent/agent-learnings.md` |
| What does the server actually do? | `server/app/engine/` and `server/app/errors.py` |

## Heard in conversation

Product facts Scott states in chat that are not already in the repo. Testing and programming lessons do not go here.

### 2026-11-23 — Tag announcements

Scott asked for every live player on web and iOS to see a short full-screen
announcement naming a player when they are tagged. Seeker tags and
out-of-bounds auto-tags both announce. Structured WebSocket event fields drive
the overlay; clients do not infer tags from status changes or parse names from
event prose.

### 2026-11-23 — Next work is hold

Scott's answer, America/New_York, about 7:34 AM: leave features alone. The next agent takes only bugs or tasks he names. The human gates (park playtest, cellular tunnel, Azure, Apple team, APNs on a phone, App Insights in the portal, TestFlight) stay his. Do not open capture the flag, another horizon mode, or an iOS/web parity project to fill the gap.

The same morning he asked for these two agent files. That process is in `docs/agent/agent-learnings.md`. It is not a product requirement.

### 2026-11-25 — Live alerts are never dropped unseen

Scott, about 4:32 PM America/New_York: do not drop unseen alerts. Queue them, and let a higher-priority alert jump ahead of lower ones in the queue. So the live-alert queue has no cap, no expiry, and no trim after the app returns from the background. This replaces the 8-alert cap, the 30 s expiry, and the "show at most 3 after background" rules in `docs/superpowers/plans/2026-11-24-alert-noise.md`. One alert is still visible at a time, for 4 seconds.

### 2026-11-25 — Alert queue rules

Scott's answers, America/New_York, about 6:16 PM. Repeats of the same news for one player (for example many "went dark" events) show as one alert entry. A tag takes priority: it interrupts a ping flash instead of waiting for its 4 seconds. Both match the current queue code on iOS and web.

### 2026-11-26 — Rescue revives eliminated hiders; event log folds on Results

Scott, America/New_York, answering the question form: Rescue targets are converted seekers still hunting and eliminated hiders, in every mode (`_rescuable` on the server). The original convert-only wording is superseded. The event log folds open on tap on the Results screens (iOS and web). The live Log chip keeps its sheet.

### 2026-12-13 — Incognito Mode MVP authorized

Scott asked to implement the Incognito design end-to-end (P1 then P2 then P3) via subagent-driven development and return only when critical or when an MVP exists. Working title remains Incognito. Classic stays QR-only. Incognito play is iOS-only; web shows iPhone required. Post-v1 spectacle (Blind Lobby vignette, role-reveal animation, Camera/Smoke/Quiet step) stays deferred. Human gates (park playtest, TestFlight, etc.) stay open.

### 2026-12-14 — Stay signed in; mode select first on Home

Scott: after login, Short-term / Long-term mode select should be the first home action. Sign-in should remember the session (checkbox) until Sign out, not prompt again on every app reload.

### 2026-12-14 — MERC42 Incognito sample lobby

Scott asked for more demo lobbies: add `MERC42` as an Incognito-mode sample lobby (reserved join code; alphabet-safe — not `HIDE42`/`MALL42`, which use I/L outside the join alphabet), modeled on the Classic `PARK42` demo, using a real-world mall as the example location. Plan: `docs/superpowers/plans/2026-12-14-hide42-incognito-demo-lobby.md` (Queens Center Mall centroid as the default arena center).

### 2026-12-14 — Mall floors and demo floor plan

Scott: limiting a mall hunt to one floor feels too restrictive and too honor-system. Apple/IMDF indoor maps stay later. The MERC42 demo lobby should still show a custom floor-plan overlay (not Apple) plus store/orientation pins.

### 2026-12-14 — Wrong-floor policy (toggleable)

Scott: in a live multi-floor game, leaving the hunt’s floors is a wrong-floor warning like out-of-bounds (warning → countdown → hider auto-tag / seeker reveal). Host-toggleable: when enforcement is off, floor-ambiguous play is fine (floor is map-only; no wrong-floor penalty). Plan: `docs/superpowers/plans/2026-12-14-hide42-incognito-demo-lobby.md` (Parts A MERC42, B overlay/pins, C floors module).

### 2026-12-15 — Post-v1 polish: no Liquid Glass

Scott: post-v1 visual polish uses Approach 1 (shared iOS motion/craft kit first, then spectacle). Do **not** adopt Liquid Glass / translucent system materials — keep solid field-manual ink chrome. Web inherits motion rules in the design doc only; iOS ships first.

### 2026-12-16 — Incognito role secrecy, shuffle announcement, build number

Scott reported that in MERC42 tapping to assign hider/seeker left some rows blank. Incognito (and so MERC42) defaults to `show_roles_globally: false` and `teammates_know_teams: true`. His decisions, America/New_York, evening:

- A host who is also a player is blind like everyone else. Nobody sees another player's role in the **lobby**, including teammates. Teammate labels (`teammates_know_teams`) appear only once the hunt has started. `show_roles_globally: true` shows everyone. (He wrote "= false" for the unless-clause; the code reads it as true.)
- Free-for-all and Assigned Targets (ring) never show other players' roles, even with `show_roles_globally` on. The view carries `hunt_structure` and clients hide role pills and the results role line for it.
- Because the host cannot see roles, tap-to-cycle on a hidden row is refused on iOS (blank role is `null`). Randomize roles is the way to assign.
- Every random shuffle bumps `roles_shuffle_seq` in the view. Host and players both get a solid "Roles shuffled" banner (with their own role unless FFA/ring) and a haptic while in the lobby.
- The `vX (build)` label shows on Home and on sign-in. The build number is the git commit count, stamped into the built Info.plist by the Run Script phase `ios/scripts/set-build-number.sh` (so it rises with each commit; uncommitted edits show the last commit's number). `CURRENT_PROJECT_VERSION` in `project.pbxproj` is only the fallback when git is missing or the clone is shallow. The TestFlight workflow checks out full history for this reason.

### 2026-12-27 — TagUp App Store MVP identity

App Store product title **TagUp** (game mode id stays lowercase **manhunt**). iOS bundle id **`app.tagup.ios`**, test target **`app.tagup.ios.tests`**. Signing team **PivotLattice LLC** (`4WD39F62FH`). Sign in with Apple audience **`app.tagup.ios`**. Release ships only short-term **Classic manhunt** and **Incognito**; other modes and voice stubs are hidden. Public production host target is **Azure Container Apps** (not a home tunnel); swap `MANHUNT_API_BASE_URL` / `VITE_API_BASE_URL` after first deploy per `infra/AZURE_ORIGIN.md`. Human handoff checklist (superseded by TagSprint): `docs/agent/tagup-app-store-handoff.md` → `docs/agent/tagsprint-app-store-handoff.md`.

### 2026-12-27 — US App Store including Texas

Scott: the TagUp App Store listing will be available in all of the United States, including Texas, and probably not anywhere else yet. Texas SB 2420 therefore applies. The iOS app must request the App Store age category through Declared Age Range when that API is available, refuse under-13 store categories, and keep the typed 13+ gate for older OS versions and for web.

### 2026-12-27 — TagUp App Store name is taken

Scott, America/New_York, about 2:37 PM: App Store Connect rejected the name TagUp as already taken. A replacement store name is not chosen yet. Bundle id `app.tagup.ios` is a separate identifier and does not have to change just because the store title changes.

### 2026-12-28 — TagSprint App Store title

Scott chose **TagSprint** as the App Store product name after TagUp was taken. User-visible app title and shipping copy say TagSprint. Game mode id stays lowercase **manhunt**. iOS bundle id, Sign in with Apple audience, APNs topic, and Keychain service stay **`app.tagup.ios`**. Human handoff: `docs/agent/tagsprint-app-store-handoff.md`.

### 2026-12-28 — App Store Support and Marketing URLs

Scott asked for App Store description, keywords, Support URL, and Marketing URL. Support URL: `https://benplic.github.io/manhunt-app/support/`. Marketing URL: `https://benplic.github.io/manhunt-app/about/`. Both sit next to the privacy policy on GitHub Pages. Listing copy: `docs/agent/tagsprint-app-store-listing.md`. The support page is static contact info plus mailto `support@manhunt.pivotlattice.app`; it does not accept a form post.

### 2026-12-28 — Three-screen panoramic App Store ad

Scott wants a three-screen App Store preview where one advertisement scene stretches across three phone-size canvases. Those three panels do not have to be in-app screenshots. Drafts: `docs/app-store-assets/panorama/`.

### 2026-12-28 — Marked App Store screenshots

Scott asked to take the five best in-app screenshots and add corner and side markup, color splash, and splash text that annotate features. Marked set: `docs/app-store-assets/screenshots-marked/`.

### 2026-12-28 — Marked screenshots at 1179×2556

Scott rejected the first marked set. He asked to pull the in-app screenshot behind the callout dots, make the type bigger with clearer typography, and make the callouts larger and easier to read. Output size is **1179 × 2556 px**.

### 2026-12-28 — PARK42 / MERC42 playtest fixes

Sample lobbies (`PARK42`, `MERC42`) keep **full demo controls on Azure and prod** unless an operator sets `MANHUNT_DEMO_CONTROLS=false`; `move_me` still works when controls are off. Incognito defaults to **periodic** map reveals (60 s / 10 s / 30 m fuzzy, seekers and hiders); **Dark** remains host-selectable. Classic must not list Incognito-only kit (Listen, Tripwire, Footprints, Walkie, Scope). MERC42 shed the broken `hide42_l1` floor overlay until the asset is fixed; floor UI stays hidden when the arena has no floors.

### 2026-12-28 — “Waking the hunt server” on prod

Scott reports the sign-in note **Waking the hunt server…** does not clear on the public build. As of this date, `curl` to the Release `MANHUNT_API_BASE_URL` FQDN (`ca-manhunt-prod…azurecontainerapps.io`) completes TLS but often returns **no HTTP body** for 60–90s—an Azure replica health problem, not only slow cold start. `manhunt.pivotlattice.app` is Cloudflare-only and was not a working API when checked (error 1033). Release now ignores a Debug-stored `manhunt.serverURL`; redeploy prod after server startup changes.

### 2026-12-29 — Incognito create rejected uwb_pulse; pulse dock layout

Scott could not create an Incognito lobby: toast `tag_policy.method has an invalid value`. The same leftover note flashed on MERC42. Pulse on the live dock grew to full screen after the Scope hold fill used an unconstrained GeometryReader; press and Scope hold gave no feedback. Demo pulse may use GPS pin distance when UWB ranges are missing (bots have no Nearby Interaction radio).

### 2026-12-29 — Playtest 2 fixes

Scott playtest follow-up on branch `cursor/playtest-2-fixes-2a9d`: create/lobby must not POST the other pack’s rule keys (Classic vs Incognito); server strips cross-pack fields but still 422s on truly unknown keys. PARK42 demo hides **Blow cover** (Incognito/MERC42 only). **Create safe** drops a temporary safe circle that leaves the map after about **60 s**. Purchase toasts use power-up titles (e.g. “Create safe”), not ids. Lobby invite copy/share icons flash a **checkmark** ~1 s. Zone-shrink map ring should sit on the new `radius_m` through the next interval (clock-lead must not keep it contracted). While **Scope** is active, seekers get a heading wedge overlay at `scope_radius_m`; hold-to-pulse shows a left-to-right progress fill with ramping haptics and a strong haptic on fire.

### 2026-12-28 — Invite links, web sign-in, and app banner

Opening an invite link with the iPhone app installed opens the app and fills in the join code. Without the app, the link opens the browser client and fills in the code there. On either client, a signed-out player's code is remembered and filled in after sign-in. Browser sign-in is Sign in with Apple only for now. Scott said the web client could instead be paused or left unverified if that proved too complicated. He also asked for an "install app or open app" banner in the browser. Setup steps are in `web/README.md`.

## Not settled

Product rename of “Incognito” (string-only later). Human park playtest of UWB pulse on two phones. **Floor ID:** engine and models remain; MERC42 sample no longer ships floors/overlays (see `docs/local/wip.md`). Altimeter-assisted or beacon-based absolute floor detection and Apple IMDF indoor maps stay deferred.
