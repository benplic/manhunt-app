# Post-v1 Visual Polish Implementation Plan (Master)

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Ship a shared iOS craft/motion kit, apply it to play-path chrome, then peak overlays (start / role-reveal / end) and Incognito Blind Lobby spectacle — without Liquid Glass and without rewriting live hunt motion.

**Architecture:** Pure domain helpers (`HuntMotion` params, `PeakKind` / `PeakCopy`, `PeakTrigger`, Blind Lobby redaction display rules) stay testable without UI. SwiftUI wrappers (`HuntPeakOverlay`, stagger, sheet helpers) consume those helpers. `AppStore` records peak intents on the same transitions that already move `screen` lobby→live→results. Tag/ping overlays stay untouched and keep their queue rules.

**Tech Stack:** SwiftUI on iOS 18, XCTest, existing `HuntColor` / `HuntPressStyle` / `TagAnnouncementOverlay` patterns. No new SPM packages. No server/engine changes for cosmetics.

**Spec:** `docs/superpowers/specs/2026-12-15-post-v1-visual-polish-design.md`

## Global Constraints

- No Liquid Glass / `UIBlurEffect` / translucent system chrome — solid `HuntColor.ink` / `inkRaised` only.
- Do not rebuild Nov 13 live animations (pin glide, clock lead, zone shrink, ping flash) or change tag announcement behavior.
- No Camera / Smoke / Quiet step; no power-up spectacle; no web implementation in this plan (web rules stay in the spec only).
- Classic and Incognito use the same peak kit and intensity; Blind Lobby spectacle is Incognito-only.
- iOS deployment target 18.0. New files under `ios/Manhunt/` and `ios/ManhuntTests/` are picked up by synchronized folders — do not edit `project.pbxproj` for new sources.
- Code, comments, docs in English. Unfinished work gets `TODO:`. Do not swallow exceptions.
- No secrets, coordinates, or tokens in logs.
- Haptics and real audio are a human gate on device; simulator cannot prove them (same as Nov 13).
- Git identity: benplic only. Branch naming: `cursor/<descriptive-name>-2a9d` unless Scott names another. Do not merge, PR, or deploy unless Scott asks.
- Do not mark remaining-benchmarks bullets done for this work unless Scott opens a benchmark for it.
- iOS check when claiming done: `xcodebuild test -project ios/Manhunt.xcodeproj -scheme Manhunt -destination 'platform=iOS Simulator,name=iPhone 16 Pro,OS=18.4'` (or the installed runtime CI uses). Single-test: `-only-testing:ManhuntTests/<ClassName>`.
- Prefer this repo’s local git `user.name` / `user.email` (benplic). Stage explicit paths only.

---

## File Structure

**Create:**

| File | Responsibility |
|------|----------------|
| `ios/Manhunt/Domain/HuntMotion.swift` | Named spring/ease presets + Reduce Motion policy helpers (pure) |
| `ios/Manhunt/Domain/HuntSpacing.swift` | Spacing scale 4/8/12/16/24 |
| `ios/Manhunt/Domain/PeakKind.swift` | `PeakKind`, durations, haptic class, audio resource names |
| `ios/Manhunt/Domain/PeakCopy.swift` | Start / role / end / duty-hint strings |
| `ios/Manhunt/Domain/PeakTrigger.swift` | Pure function: previous vs next match/screen → optional `PeakKind` |
| `ios/Manhunt/Domain/BlindLobbyChrome.swift` | Redaction display rules (when to show tape vs name) |
| `ios/Manhunt/HuntPeakOverlay.swift` | Full-screen peak UI shell |
| `ios/Manhunt/HuntStagger.swift` | Stagger modifier for list/card entrances |
| `ios/Manhunt/HuntSheetStyle.swift` | Solid sheet presentation helpers |
| `ios/Manhunt/HuntPeakAudio.swift` | Play bundled CAF if allowed; no-op if missing/muted |
| `ios/Manhunt/BlindLobbyVignette.swift` | Static darker ink + edge vignette (no glass) |
| `ios/Manhunt/RedactedNameMark.swift` | Tape/bar mark for Blind Lobby roster rows |
| `ios/ManhuntTests/HuntMotionTests.swift` | Motion + Reduce Motion policy |
| `ios/ManhuntTests/PeakTriggerTests.swift` | Peak firing rules |
| `ios/ManhuntTests/PeakCopyTests.swift` | Copy strings |
| `ios/ManhuntTests/BlindLobbyChromeTests.swift` | Redaction rules |

**Modify (representative):**

| File | Change |
|------|--------|
| `ios/Manhunt/Theme.swift` | Title tracking helpers; keep palette |
| `ios/Manhunt/ButtonFeedback.swift` | Point press spring at `HuntMotion.press` |
| `ios/Manhunt/Components.swift` | Spacing + optional stagger on shared chrome |
| `ios/Manhunt/RootView.swift` | Mount `HuntPeakOverlay`; keep tag overlay |
| `ios/Manhunt/Store/AppStore.swift` | `peakAnnouncement` state; call `PeakTrigger` on view/screen transitions |
| `ios/Manhunt/HomeView.swift` | Stagger cards; spacing; press already mostly present |
| `ios/Manhunt/LobbyView.swift` | Sheet style, stagger roster, Blind Lobby chrome, matched join code id |
| `ios/Manhunt/CreateGameView.swift` | Spacing + press consistency |
| `ios/Manhunt/ResultsView.swift` | Spacing; matched title id for end handoff |
| `ios/Manhunt/Account/AccountView.swift` | Sheet/press tokens |
| `ios/Manhunt/ArenaEditorView.swift` / `PresetEditorView.swift` | Press + sheet tokens only |
| `ios/Manhunt/Domain/LobbyCopy.swift` | Blind Lobby spectacle / redacted copy |
| `docs/superpowers/specs/2026-12-15-post-v1-visual-polish-design.md` | Status → implemented when tasks close |

**Do not modify for this plan:** `PlayerGlide`, `PingFlashOverlay`, `TagAnnouncementOverlay` behavior, server engine, web client.

**Audio assets (optional until Task 7):** `ios/Manhunt/Resources/Audio/peak_start.caf`, `peak_role.caf`, `peak_end.caf`, `blind_lobby_on.caf`. Missing file = silent success. Scott may drop real cues later; do not block overlay on load failure.

---

### Task 1: HuntMotion + HuntSpacing + Theme type tidy

**Files:**
- Create: `ios/Manhunt/Domain/HuntMotion.swift`
- Create: `ios/Manhunt/Domain/HuntSpacing.swift`
- Create: `ios/ManhuntTests/HuntMotionTests.swift`
- Modify: `ios/Manhunt/Theme.swift`
- Modify: `ios/Manhunt/ButtonFeedback.swift` (wire press spring to `HuntMotion`)

**Interfaces:**
- Produces:
  - `HuntMotion.press` → `Animation` (response 0.22, dampingFraction 1.0 when not reduced; nil/identity policy when reduced)
  - `HuntMotion.ui` → standard chrome spring (response 0.32, dampingFraction 1.0)
  - `HuntMotion.sheet` → sheet spring (response 0.30, dampingFraction 0.92) — slight underdamp only for sheet settle; still no Liquid Glass
  - `HuntMotion.peakEnter` / `peakExit` → enter ~0.35 critically damped; exit faster (~0.22)
  - `HuntMotion.allowsTravel(reduceMotion: Bool) -> Bool`
  - `HuntMotion.entranceScale(reduceMotion: Bool) -> CGFloat` → `1` if reduced else `0.96`
  - `HuntSpacing.xxs…xl` → `CGFloat` 4, 8, 12, 16, 24
  - `HuntFont.titleTracking(for size: CGFloat) -> CGFloat` → negative tracking for large titles

- [ ] **Step 1: Write the failing tests**

```swift
import XCTest
@testable import Manhunt

final class HuntMotionTests: XCTestCase {
    func testEntranceScaleNeverZero() {
        XCTAssertGreaterThanOrEqual(HuntMotion.entranceScale(reduceMotion: false), 0.96)
        XCTAssertEqual(HuntMotion.entranceScale(reduceMotion: true), 1)
    }

    func testAllowsTravelRespectsReduceMotion() {
        XCTAssertTrue(HuntMotion.allowsTravel(reduceMotion: false))
        XCTAssertFalse(HuntMotion.allowsTravel(reduceMotion: true))
    }

    func testSpacingScale() {
        XCTAssertEqual(HuntSpacing.xxs, 4)
        XCTAssertEqual(HuntSpacing.xs, 8)
        XCTAssertEqual(HuntSpacing.sm, 12)
        XCTAssertEqual(HuntSpacing.md, 16)
        XCTAssertEqual(HuntSpacing.lg, 24)
    }

    func testLargeTitleTrackingIsNegative() {
        XCTAssertLessThan(HuntFont.titleTracking(for: 40), 0)
        XCTAssertEqual(HuntFont.titleTracking(for: 17), 0, accuracy: 0.001)
    }
}
```

- [ ] **Step 2: Run tests — expect FAIL** (types missing)

```bash
xcodebuild test -project ios/Manhunt.xcodeproj -scheme Manhunt \
  -destination 'platform=iOS Simulator,name=iPhone 16 Pro,OS=18.4' \
  -only-testing:ManhuntTests/HuntMotionTests
```

- [ ] **Step 3: Implement minimal domain + Theme + ButtonFeedback wire**

```swift
// ios/Manhunt/Domain/HuntMotion.swift
import SwiftUI

/// Shared motion presets. Critically damped by default (Apple / Emil: no bounce on chrome).
enum HuntMotion {
    static func allowsTravel(reduceMotion: Bool) -> Bool { !reduceMotion }

    static func entranceScale(reduceMotion: Bool) -> CGFloat {
        reduceMotion ? 1 : 0.96
    }

    static var press: Animation {
        .spring(response: 0.22, dampingFraction: 1.0)
    }

    static var ui: Animation {
        .spring(response: 0.32, dampingFraction: 1.0)
    }

    static var sheet: Animation {
        .spring(response: 0.30, dampingFraction: 0.92)
    }

    static var peakEnter: Animation {
        .spring(response: 0.35, dampingFraction: 1.0)
    }

    static var peakExit: Animation {
        .spring(response: 0.22, dampingFraction: 1.0)
    }
}
```

```swift
// ios/Manhunt/Domain/HuntSpacing.swift
import CoreGraphics

enum HuntSpacing {
    static let xxs: CGFloat = 4
    static let xs: CGFloat = 8
    static let sm: CGFloat = 12
    static let md: CGFloat = 16
    static let lg: CGFloat = 24
}
```

In `Theme.swift`, add:

```swift
extension HuntFont {
    /// Large display titles tighten; body-sized stays neutral.
    static func titleTracking(for size: CGFloat) -> CGFloat {
        if size >= 28 { return -0.02 * size / 28 }
        return 0
    }
}
```

In `ButtonFeedback.swift`, replace the press `.animation(.spring(response: 0.22, dampingFraction: 0.7), …)` with:

```swift
.animation(reduceMotion ? nil : HuntMotion.press, value: configuration.isPressed)
```

Keep scale `0.96` and Reduce Motion dropping scale (already present).

- [ ] **Step 4: Re-run HuntMotionTests — expect PASS**

- [ ] **Step 5: Commit**

```bash
git add ios/Manhunt/Domain/HuntMotion.swift ios/Manhunt/Domain/HuntSpacing.swift \
  ios/Manhunt/Theme.swift ios/Manhunt/ButtonFeedback.swift \
  ios/ManhuntTests/HuntMotionTests.swift
git commit -m "$(cat <<'EOF'
feat(ios): add HuntMotion and spacing tokens for post-v1 polish

EOF
)"
```

---

### Task 2: PeakKind, PeakCopy, PeakTrigger (pure)

**Files:**
- Create: `ios/Manhunt/Domain/PeakKind.swift`
- Create: `ios/Manhunt/Domain/PeakCopy.swift`
- Create: `ios/Manhunt/Domain/PeakTrigger.swift`
- Create: `ios/ManhuntTests/PeakCopyTests.swift`
- Create: `ios/ManhuntTests/PeakTriggerTests.swift`

**Interfaces:**
- Consumes: existing `GamePhase` / role enums from DTOs (`PlayerRole`, phase on `PlayerViewDTO` or match snapshot types already in tree)
- Produces:
  - `enum PeakKind: Equatable { case start, roleReveal, end }`
  - `PeakKind.durationSeconds: TimeInterval` → start 1.4, roleReveal 1.8, end 1.5
  - `PeakKind.earlyDismissAfterSeconds` → 0.4
  - `PeakKind.audioResourceName: String` → `peak_start` / `peak_role` / `peak_end`
  - `PeakCopy.startTitle(presetId: String?) -> String`
  - `PeakCopy.roleTitle(role: PlayerRole) -> String`
  - `PeakCopy.roleDutyHint(role: PlayerRole) -> String`
  - `PeakCopy.endTitle(winner: String?) -> String` — map server winner label; fallback `"HUNT OVER"`
  - `struct PeakTriggerInput` with previous/next screen, previous/next phase, previous/next role
  - `PeakTrigger.peak(from:to:) -> PeakKind?`

**Trigger rules (lock these in tests):**

1. `start` when screen moves to `.live` from `.lobby` (or from safety-delayed enter live) — once per enterLive.
2. `roleReveal` when `you.role` changes from `.unassigned` (or nil/unknown) to `.hider` or `.seeker` while in lobby or on the live transition. Prefer firing on the live entry if role was assigned in the same snapshot that entered live — still one role peak per assignment.
3. `end` when screen moves to `.results`.
4. Never emit a peak for ping/tag. Never emit start when already `.live`. Reduce Motion does not change *whether* a peak fires — only how the overlay animates.

- [ ] **Step 1: Write failing PeakCopy + PeakTrigger tests**

```swift
import XCTest
@testable import Manhunt

final class PeakCopyTests: XCTestCase {
    func testStartTitles() {
        XCTAssertEqual(PeakCopy.startTitle(presetId: "classic"), "HUNT STARTED")
        XCTAssertEqual(PeakCopy.startTitle(presetId: "incognito"), "HUNT STARTED")
    }

    func testRoleTitlesAndHints() {
        XCTAssertEqual(PeakCopy.roleTitle(role: .hider), "HIDER")
        XCTAssertEqual(PeakCopy.roleTitle(role: .seeker), "SEEKER")
        XCTAssertFalse(PeakCopy.roleDutyHint(role: .hider).isEmpty)
        XCTAssertFalse(PeakCopy.roleDutyHint(role: .seeker).isEmpty)
    }

    func testEndTitles() {
        XCTAssertEqual(PeakCopy.endTitle(winner: "hiders"), "HIDERS WIN")
        XCTAssertEqual(PeakCopy.endTitle(winner: "seekers"), "SEEKERS WIN")
        XCTAssertEqual(PeakCopy.endTitle(winner: nil), "HUNT OVER")
    }
}

final class PeakTriggerTests: XCTestCase {
    func testLobbyToLiveEmitsStart() {
        let peak = PeakTrigger.peak(
            from: .init(screen: .lobby, phase: .lobby, role: .hider),
            to: .init(screen: .live, phase: .headStart, role: .hider)
        )
        XCTAssertEqual(peak, .start)
    }

    func testRoleAssignmentEmitsRoleReveal() {
        let peak = PeakTrigger.peak(
            from: .init(screen: .lobby, phase: .lobby, role: .unassigned),
            to: .init(screen: .lobby, phase: .lobby, role: .seeker)
        )
        XCTAssertEqual(peak, .roleReveal)
    }

    func testLiveToResultsEmitsEnd() {
        let peak = PeakTrigger.peak(
            from: .init(screen: .live, phase: .active, role: .hider),
            to: .init(screen: .results, phase: .ended, role: .hider)
        )
        XCTAssertEqual(peak, .end)
    }

    func testAlreadyLiveDoesNotRetriggerStart() {
        let peak = PeakTrigger.peak(
            from: .init(screen: .live, phase: .headStart, role: .hider),
            to: .init(screen: .live, phase: .active, role: .hider)
        )
        XCTAssertNil(peak)
    }

    /// If both start and role could apply on the same transition, prefer roleReveal
    /// only when role just assigned; otherwise start. Documented: role assign in lobby
    /// first, then start on enterLive — two peaks sequential is OK.
    func testUnassignedEnteringLiveWithRoleEmitsStartNotDouble() {
        // Role already hider before enter live → start only.
        let peak = PeakTrigger.peak(
            from: .init(screen: .lobby, phase: .lobby, role: .hider),
            to: .init(screen: .live, phase: .headStart, role: .hider)
        )
        XCTAssertEqual(peak, .start)
    }
}
```

Adjust `PlayerRole.unassigned` to whatever the tree actually uses (`nil` optional or `.unassigned`). If role is `PlayerRole?`, use optional in `PeakTriggerInput`.

- [ ] **Step 2: Run — expect FAIL**

- [ ] **Step 3: Implement PeakKind, PeakCopy, PeakTrigger**

```swift
enum PeakKind: Equatable {
    case start, roleReveal, end

    var durationSeconds: TimeInterval {
        switch self {
        case .start: 1.4
        case .roleReveal: 1.8
        case .end: 1.5
        }
    }

    var earlyDismissAfterSeconds: TimeInterval { 0.4 }

    var audioResourceName: String {
        switch self {
        case .start: "peak_start"
        case .roleReveal: "peak_role"
        case .end: "peak_end"
        }
    }
}

enum PeakCopy {
    static func startTitle(presetId: String?) -> String { "HUNT STARTED" }

    static func roleTitle(role: PlayerRole) -> String {
        switch role {
        case .hider: "HIDER"
        case .seeker: "SEEKER"
        default: "READY"
        }
    }

    static func roleDutyHint(role: PlayerRole) -> String {
        switch role {
        case .hider: "Run. Stay dark."
        case .seeker: "Find them."
        default: ""
        }
    }

    static func endTitle(winner: String?) -> String {
        switch winner?.lowercased() {
        case "hiders", "hider": return "HIDERS WIN"
        case "seekers", "seeker": return "SEEKERS WIN"
        case .none: return "HUNT OVER"
        default: return "HUNT OVER"
        }
    }
}
```

Implement `PeakTrigger.peak` with the priority: if screen → `.results` then `.end`; else if role newly assigned hider/seeker then `.roleReveal`; else if screen lobby→live then `.start`; else nil.

- [ ] **Step 4: Tests PASS**

- [ ] **Step 5: Commit** `feat(ios): add peak copy and trigger rules`

---

### Task 3: HuntPeakOverlay + HuntPeakAudio shell

**Files:**
- Create: `ios/Manhunt/HuntPeakOverlay.swift`
- Create: `ios/Manhunt/HuntPeakAudio.swift`
- Modify: `ios/Manhunt/RootView.swift` (mount overlay; do not remove tag overlay)
- Test: extend `PeakTriggerTests` or add lightweight model test for `PeakAnnouncement` equatable id

**Interfaces:**
- Consumes: `PeakKind`, `PeakCopy`, `HuntMotion`, `HuntPeakAudio.play(resourceName:)`
- Produces:
  - `struct PeakAnnouncement: Equatable, Identifiable` with `id: UUID`, `kind: PeakKind`, `title: String`, `subtitle: String?`, `accent: PeakAccent` (`.neutral`, `.hider`, `.seeker`, `.signal`)
  - `HuntPeakOverlay(announcement: PeakAnnouncement?, onFinished: () -> Void)`
  - Early tap-through after `kind.earlyDismissAfterSeconds`
  - Reduce Motion: opacity only, scale stuck at 1
  - Allows hit testing only for early dismiss; after dismiss, `allowsHitTesting(false)` during fade

**Visual (must match spec):**

| Kind | Accent | Extra |
|------|--------|-------|
| start | signal underline tick | title only |
| roleReveal | hider/seeker edge wash (solid Color opacity, **no blur glass**) | title + duty subtitle |
| end | winner accent edge wash | title + optional “Results” subtitle |

Mirror `TagAnnouncementOverlay`’s show/fade pattern (keep mounted through fade-out). Prefer `HuntMotion.peakEnter` / `peakExit` instead of ad-hoc easings.

- [ ] **Step 1: Add `PeakAnnouncement` + audio helper tests** (audio helper: `HuntPeakAudio.resourceURL(named:)` returns nil for missing — pure)

```swift
func testMissingAudioResourceReturnsNil() {
    XCTAssertNil(HuntPeakAudio.resourceURL(named: "definitely_missing_peak_cue_zz"))
}
```

- [ ] **Step 2: Implement audio + overlay**

```swift
enum HuntPeakAudio {
    static func resourceURL(named name: String) -> URL? {
        Bundle.main.url(forResource: name, withExtension: "caf")
    }

    /// Silent no-op if missing. Respect silent switch via .ambient or .soloAmbient —
    /// use AVAudioSession category that respects the switch (`.ambient`).
    static func play(resourceName: String) {
        guard let url = resourceURL(named: resourceName) else { return }
        // TODO: if in-app mute lands later, gate here.
        // Play with AVAudioPlayer; catch and ignore load errors (do not throw into UI).
        _ = url
    }
}
```

Wire a real `AVAudioPlayer` in the same file; on failure log nothing sensitive and return.

Overlay sketch:

```swift
struct HuntPeakOverlay: View {
    var announcement: PeakAnnouncement?
    var onFinished: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    // shown/visible/hideTask pattern like TagAnnouncementOverlay
    // scaleEffect(HuntMotion.entranceScale(reduceMotion: reduceMotion)) while entering
    // sensoryFeedback on commit; HuntPeakAudio.play on same update
}
```

- [ ] **Step 3: Mount in `RootView` above content, sibling to tag overlay**

```swift
HuntPeakOverlay(announcement: store.peakAnnouncement) {
    store.clearPeakAnnouncement()
}
```

- [ ] **Step 4: Compile + unit tests PASS** (UI smoke later with store)

- [ ] **Step 5: Commit** `feat(ios): add HuntPeakOverlay shell and peak audio helper`

---

### Task 4: AppStore peak wiring

**Files:**
- Modify: `ios/Manhunt/Store/AppStore.swift`
- Modify: `ios/ManhuntTests/AppStoreTests.swift` (or new `PeakStoreTests.swift`)

**Interfaces:**
- Consumes: `PeakTrigger`, `PeakCopy`, `PeakAnnouncement`
- Produces:
  - `var peakAnnouncement: PeakAnnouncement?`
  - `func clearPeakAnnouncement()`
  - Private helper `func considerPeaks(from:to:)` called from `performEnterLive()`, results transition (~line 1377 / 2399), and snapshot apply when role changes in lobby

**Rules:**
- When presenting a new peak, replace any existing peak (peaks are rare; do not build a queue that fights tag alerts). Tag announcements keep their own path.
- Build `PeakAnnouncement` with copy + accent from role/winner.
- Winner string: use whatever Results already reads from the snapshot (find existing winner field in DTOs — do not invent server fields).

- [ ] **Step 1: Failing store test** — preview/fake store: lobby→`performEnterLive` sets `peakAnnouncement?.kind == .start`; clear works; live→results sets `.end`.

- [ ] **Step 2: Implement wiring in AppStore**

- [ ] **Step 3: Tests PASS**

- [ ] **Step 4: Commit** `feat(ios): fire peak announcements on live and results transitions`

---

### Task 5: Chrome — stagger, sheet, spacing on play path

**Files:**
- Create: `ios/Manhunt/HuntStagger.swift`
- Create: `ios/Manhunt/HuntSheetStyle.swift`
- Modify: `HomeView.swift`, `LobbyView.swift`, `CreateGameView.swift`, `ResultsView.swift`, `Account/AccountView.swift`, `Components.swift` (`ScreenHeader` spacing)

**Interfaces:**
- Produces:
  - `func huntStagger(index: Int, reduceMotion: Bool) -> some View` modifier — delay `min(index, 8) * 0.05` with slight non-uniformity (0, 50, 90, 120… ms per Emil); opacity+offsetY 8→0 using `HuntMotion.ui`; if reduceMotion, no offset
  - `huntSolidSheet()` helper — presentation background `HuntColor.inkRaised`, detents as today; animation `HuntMotion.sheet`

**Do:** Apply stagger to home family/submode cards and lobby roster rows. Apply spacing tokens to padding that is obviously magic-number dense. Keep live HUD alone.

**Do not:** Custom NavigationStack phase wipes. No glass.

- [ ] **Step 1: Unit-test stagger delay function** (pure)

```swift
func testStaggerDelayCapsAndNonZero() {
    XCTAssertEqual(HuntStagger.delay(for: 0), 0, accuracy: 0.0001)
    XCTAssertGreaterThan(HuntStagger.delay(for: 1), 0)
    XCTAssertEqual(HuntStagger.delay(for: 99), HuntStagger.delay(for: 8), accuracy: 0.0001)
}
```

- [ ] **Step 2: Implement stagger + sheet helpers; apply to Home + Lobby**

- [ ] **Step 3: Apply Results + Account + CreateGame spacing/press consistency**

- [ ] **Step 4: Manual simulator smoke** (home→create→lobby). Commit `feat(ios): apply stagger and spacing to play-path chrome`

---

### Task 6: Softened matched navigation

**Files:**
- Modify: `HomeView.swift` / join-code UI, `LobbyView.swift`, `ResultsView.swift`
- Optional namespace: `ios/Manhunt/Domain/HuntMatchedNav.swift` with `static let joinCode = "hunt.joinCode"` and `static let resultsTitle = "hunt.resultsTitle"`

**Interfaces:**
- Produces: shared `@Namespace` from Root or store-free local namespaces where views are not in one hierarchy — if `RootView` switches screens via `store.screen` (not NavigationStack push), **matchedGeometryEffect may not interpolate across replacements**. 

**Recommendation locked in this plan:** If matched geometry cannot run across `RootView` screen switches, implement **softened continuity** instead: same typography/position for join code in lobby header and home join field (visual twin), and results title style matching end-peak title — without forcing a fake NavigationStack rewrite.

- [ ] **Step 1: Audit** — confirm screens are swapped in `RootView` (they are). Document in a code comment on `HuntMatchedNav` why true matched geometry is skipped across screen swaps.

- [ ] **Step 2: Implement visual twin styling** (join code chip + lobby header code use the same font/tracking/background). End peak title font matches Results header.

- [ ] **Step 3: Commit** `feat(ios): align join code and results title continuity`

---

### Task 7: Peak audio assets (optional placeholders) + Blind Lobby enable cue hook

**Files:**
- Create directory `ios/Manhunt/Resources/Audio/` (synchronized)
- Add four short CAF files **or** leave absent and keep silent path green
- Modify: Blind Lobby toggle success path to call `HuntPeakAudio.play(resourceName: "blind_lobby_on")` once when enabling

If generating assets is blocked, skip files and leave `TODO: drop Scott-approved CAF cues into Resources/Audio`. Tests already cover nil URL.

- [ ] **Step 1: Ensure missing audio does not crash** (already Task 3)
- [ ] **Step 2: Hook enable Blind Lobby play**
- [ ] **Step 3: Commit** `feat(ios): hook Blind Lobby enable audio cue`

---

### Task 8: Blind Lobby spectacle chrome

**Files:**
- Create: `ios/Manhunt/Domain/BlindLobbyChrome.swift`
- Create: `ios/Manhunt/BlindLobbyVignette.swift`
- Create: `ios/Manhunt/RedactedNameMark.swift`
- Create: `ios/ManhuntTests/BlindLobbyChromeTests.swift`
- Modify: `LobbyView.swift`, `LobbyCopy.swift`

**Interfaces:**
- Produces:
  - `BlindLobbyChrome.shouldRedactName(blindLobby: Bool, isSelf: Bool, revealName: Bool) -> Bool`
  - Spec behavior: when Blind Lobby on, redact others’ names until rules say involved; **always show player count**; self may show as “You” without leaking others
  - Until server/P2 fully hides names in the DTO, client still redacts **display** when `blindLobby == true` && not self (presentation layer). If DTO already blanks names, show tape on empty/placeholder too.
  - `BlindLobbyVignette` — solid darker overlay gradients via `Color.black.opacity` edges only (no `Material`, no blur glass)
  - Enable toggle: selection haptic + one-shot vignette intensify using `HuntMotion.ui`

```swift
final class BlindLobbyChromeTests: XCTestCase {
    func testRedactsOthersWhenBlind() {
        XCTAssertTrue(BlindLobbyChrome.shouldRedactName(blindLobby: true, isSelf: false, revealName: false))
        XCTAssertFalse(BlindLobbyChrome.shouldRedactName(blindLobby: true, isSelf: true, revealName: false))
        XCTAssertFalse(BlindLobbyChrome.shouldRedactName(blindLobby: false, isSelf: false, revealName: false))
        XCTAssertFalse(BlindLobbyChrome.shouldRedactName(blindLobby: true, isSelf: false, revealName: true))
    }
}
```

Lobby copy additions:

```swift
static let blindLobbyOnGuest = "Blind Lobby is on. Names stay hidden until a tag involves you."
static let redactedPlayer = "Hidden player"
```

- [ ] **Step 1: Failing chrome tests**
- [ ] **Step 2: Implement rules + vignette + redaction mark; wire LobbyView**
- [ ] **Step 3: Tests PASS + simulator smoke on Incognito empty lobby toggle**
- [ ] **Step 4: Commit** `feat(ios): Blind Lobby vignette and name redaction chrome`

---

### Task 9: Editors — shared tokens only

**Files:**
- Modify: `ArenaEditorView.swift`, `PresetEditorView.swift`, any editor sheets still on `.plain` that should be `.huntPress`

**Interfaces:**
- Consumes: `HuntPressStyle`, `HuntSheetStyle` / solid backgrounds
- No stagger theater, no peaks, no vignette

- [ ] **Step 1: Grep editors for `buttonStyle(.plain)` custom buttons; switch custom chrome to `.huntPress`**
- [ ] **Step 2: Solid sheet backgrounds where editor sheets use system material — replace with `HuntColor.inkRaised` if any glass slipped in**
- [ ] **Step 3: Commit** `fix(ios): align editor press and sheet tokens with polish kit`

---

### Task 10: Copy pass + empty/error tidy on touched screens

**Files:**
- Modify: `PeakCopy.swift` (only if Scott vetoes drafts), `LobbyCopy.swift`, `HomeCopy.swift` only for awkward lines found while polishing
- Home/Lobby/Results empty states: one sentence + one action

Draft peaks (veto freely):

| Key | String |
|-----|--------|
| start | `HUNT STARTED` |
| hider | `HIDER` / `Run. Stay dark.` |
| seeker | `SEEKER` / `Find them.` |
| end hiders | `HIDERS WIN` |
| end seekers | `SEEKERS WIN` |
| end other | `HUNT OVER` |

- [ ] **Step 1: Update PeakCopyTests if strings change**
- [ ] **Step 2: Commit** `docs(ios): finalize peak and Blind Lobby copy`

---

### Task 11: Regression + human gates + spec closeout

**Files:**
- Modify: spec status → `implemented` (or `implemented, device audio/haptics pending`)
- Append lesson to `docs/agent/agent-learnings.md` only if a verified pitfall appears
- Do **not** check remaining-benchmarks unless Scott opened one

- [ ] **Step 1: Run full iOS test target** (or at least ManhuntTests classes touched). Do not claim pass without seeing it.

```bash
xcodebuild test -project ios/Manhunt.xcodeproj -scheme Manhunt \
  -destination 'platform=iOS Simulator,name=iPhone 16 Pro,OS=18.4'
```

- [ ] **Step 2: Manual simulator checklist**
  - Home cards stagger; lobby roster stagger
  - Enter live → start peak; assign role in lobby → role peak; end game → end peak
  - Reduce Motion on: peaks cross-fade only
  - Blind Lobby on: vignette + redacted rows; count visible
  - Ping + tag still work
  - No glass chrome anywhere new

- [ ] **Step 3: Human device gate (Scott)** — haptics + audio on a phone; silent switch mutes audio

- [ ] **Step 4: Commit** `docs: mark post-v1 visual polish implemented (device audio/haptics pending)` if accurate

---

## Self-review (plan vs spec)

| Spec requirement | Task |
|------------------|------|
| Shared kit first | 1–3 |
| No Liquid Glass | Global + Tasks 5, 8, 9 |
| Chrome nav/home/lobby/results | 5–6 |
| Peaks start/role/end defined | 2–4 |
| Same intensity Classic + Incognito | 2–4 (preset only changes copy if needed; default same) |
| Blind Lobby spectacle | 7–8 |
| Editors tokens only | 9 |
| Audio + copy | 7, 10 |
| Web rules only | Spec; no web tasks |
| Keep live/tag/ping | Global; Task 11 smoke |
| Reduce Motion | 1, 3, 8 |

Placeholder scan: no TBD steps; audio files explicitly optional with silent path. Matched geometry limitation called out with fallback in Task 6.

---

## Execution handoff

**Plan complete and saved to `docs/superpowers/plans/2026-12-15-post-v1-visual-polish.md`.**

Two execution options:

1. **Subagent-Driven (recommended)** — fresh subagent per task, review between tasks  
2. **Inline Execution** — execute in this session with executing-plans checkpoints  

Which approach?
