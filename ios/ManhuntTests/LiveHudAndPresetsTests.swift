import XCTest
@testable import Manhunt

final class LiveHudAndPresetsTests: XCTestCase {
    func testArenaBoundaryCircleRoundTripsJSON() throws {
        let center = GeoPoint(latitude: 40.6616, longitude: -73.9688)
        let arena = Arena(
            id: UUID(),
            name: "Circle Meadow",
            boundary: Polygon(vertices: [
                GeoPoint(latitude: 40.662, longitude: -73.968),
                GeoPoint(latitude: 40.661, longitude: -73.968),
                GeoPoint(latitude: 40.661, longitude: -73.969),
            ]),
            zones: [],
            boundaryCircle: CircleBoundary(center: center, radiusMeters: 180)
        )
        let data = try JSONEncoder().encode(arena)
        let decoded = try JSONDecoder().decode(Arena.self, from: data)
        XCTAssertEqual(decoded.boundaryCircle, arena.boundaryCircle)
        XCTAssertEqual(decoded.asVisual().boundaryCircle, arena.boundaryCircle)
    }

    func testPlayerViewDecodesTimersWithAndWithoutZone() throws {
        let base = """
        {
          "game_id": "00000000-0000-0000-0000-000000000010",
          "join_code": "TACO42",
          "phase": "head_start",
          "phase_remaining_s": 45,
          "game_elapsed_s": 15,
          "time_limit_remaining_s": 1785,
          "you": {
            "player_id": "00000000-0000-0000-0000-000000000011",
            "role": "seeker",
            "status": "active",
            "is_host": true,
            "bounds": {"phase": "inside", "remaining_s": null},
            "safe_zone": null,
            "points": 100
          },
          "players": [],
          "reveals": [],
          "banners": [],
          "result": null
        }
        """
        let older = try JSONDecoder().decode(PlayerViewDTO.self, from: Data(base.utf8))
        XCTAssertNil(older.timers)

        let withTimers = """
        {
          "game_id": "00000000-0000-0000-0000-000000000010",
          "join_code": "TACO42",
          "phase": "head_start",
          "phase_remaining_s": 45,
          "game_elapsed_s": 15,
          "time_limit_remaining_s": 1785,
          "timers": {
            "head_start_s": 60,
            "time_limit_s": 1800,
            "reveal_interval_s": 60,
            "next_reveal_in_s": 45,
            "zone": {"radius_m": 400.0, "next_radius_m": 300.0, "shrinks_in_s": 345}
          },
          "you": {
            "player_id": "00000000-0000-0000-0000-000000000011",
            "role": "seeker",
            "status": "active",
            "is_host": true,
            "bounds": {"phase": "inside", "remaining_s": null},
            "safe_zone": null,
            "points": 100
          },
          "players": [],
          "reveals": [],
          "banners": [],
          "result": null
        }
        """
        let newer = try JSONDecoder().decode(PlayerViewDTO.self, from: Data(withTimers.utf8))
        XCTAssertEqual(newer.timers?.headStartS, 60)
        XCTAssertEqual(newer.timers?.timeLimitS, 1800)
        XCTAssertEqual(newer.timers?.revealIntervalS, 60)
        XCTAssertEqual(newer.timers?.nextRevealInS, 45)
        XCTAssertEqual(newer.timers?.zone?.radiusM, 400.0)
        XCTAssertEqual(newer.timers?.zone?.nextRadiusM, 300.0)
        XCTAssertEqual(newer.timers?.zone?.shrinksInS, 345)
    }

    func testPlayerViewDecodesWithoutConvertedFromHider() throws {
        // Overnight Rescue added converted_from_hider. Home servers that have
        // not redeployed omit it; Swift still required the key with a default.
        let json = """
        {
          "game_id": "00000000-0000-0000-0000-000000000010",
          "join_code": "TACO42",
          "phase": "lobby",
          "phase_remaining_s": null,
          "game_elapsed_s": 0,
          "time_limit_remaining_s": null,
          "you": {
            "player_id": "00000000-0000-0000-0000-000000000011",
            "role": "seeker",
            "status": "active",
            "is_host": true,
            "bounds": {"phase": "inside", "remaining_s": null},
            "safe_zone": null,
            "points": 0
          },
          "players": [
            {
              "player_id": "00000000-0000-0000-0000-000000000011",
              "display_name": "Ben",
              "role": "seeker",
              "status": "active",
              "is_host": true,
              "points": 0
            }
          ],
          "reveals": [],
          "banners": [],
          "result": null
        }
        """
        let view = try JSONDecoder().decode(PlayerViewDTO.self, from: Data(json.utf8))
        XCTAssertEqual(view.players.first?.convertedFromHider, false)
        XCTAssertEqual(view.players.first?.displayName, "Ben")
    }

    func testIncognitoDecodesHiddenPlayerRoleAsNil() throws {
        let you = UUID()
        let other = UUID()
        let json = """
        {
          "game_id": "00000000-0000-0000-0000-000000000012",
          "join_code": "MERC42",
          "phase": "lobby",
          "game_elapsed_s": 0,
          "you": {
            "player_id": "\(you.uuidString)",
            "role": "hider",
            "status": "active",
            "is_host": true,
            "bounds": {"phase": "inside", "remaining_s": null},
            "points": 0
          },
          "players": [
            {
              "player_id": "\(you.uuidString)",
              "display_name": "Casey",
              "role": "hider",
              "status": "active",
              "is_host": true
            },
            {
              "player_id": "\(other.uuidString)",
              "display_name": "Riley Chen",
              "role": null,
              "status": "active",
              "is_host": false
            }
          ],
          "reveals": [],
          "banners": [],
          "result": null
        }
        """
        let view = try JSONDecoder().decode(PlayerViewDTO.self, from: Data(json.utf8))
        XCTAssertEqual(view.you.role, .hider)
        let hidden = view.players.first { $0.playerId == other }
        XCTAssertNil(hidden?.role)
    }

    func testOfflineSchemaIncludesZoneShrink() {
        let modules = ModuleForm.offlineModules()
        let shrink = modules.first { $0.id == "zone_shrink" }
        XCTAssertNotNil(shrink)
        XCTAssertEqual(shrink?.tracksEnabled, true)
        XCTAssertEqual(shrink?.enabled, false)
        XCTAssertEqual(shrink?.rows.map(\.id), ["every", "shrink_to", "min_radius_m"])
    }

    func testOfflineSchemaIncludesFloorsEnforceToggle() {
        let floors = ModuleForm.offlineModules().first { $0.id == "floors" }
        XCTAssertNotNil(floors)
        XCTAssertEqual(floors?.rows.first?.id, "enforced")
        XCTAssertEqual(floors?.rows.first?.title, "Enforce floors")
        if case .toggle = floors?.rows.first?.control { } else {
            XCTFail("Expected enforced bool toggle")
        }
    }

    func testPlayerViewDecodesYouFloorFields() throws {
        let json = """
        {
          "game_id": "00000000-0000-0000-0000-000000000020",
          "join_code": "MERC42",
          "phase": "active",
          "game_elapsed_s": 10,
          "you": {
            "player_id": "00000000-0000-0000-0000-000000000021",
            "role": "hider",
            "status": "active",
            "is_host": false,
            "bounds": {"phase": "inside", "remaining_s": null},
            "floor_id": "L1",
            "floor": {"phase": "countdown", "remaining_s": 8},
            "safe_zone": null,
            "points": 0
          },
          "players": [{
            "player_id": "00000000-0000-0000-0000-000000000022",
            "display_name": "Alex",
            "role": "seeker",
            "status": "active",
            "is_host": true,
            "floor_id": "L2",
            "location": {
              "lat": 40.66,
              "lon": -73.97,
              "accuracy_m": 5,
              "at": "2026-12-14T12:00:00Z",
              "kind": "live"
            }
          }],
          "reveals": [],
          "banners": [],
          "result": null
        }
        """
        let view = try JSONDecoder().decode(PlayerViewDTO.self, from: Data(json.utf8))
        XCTAssertEqual(view.you.floorId, "L1")
        XCTAssertEqual(view.you.floor.phase, "countdown")
        XCTAssertEqual(view.you.floor.remainingS, 8)
        XCTAssertTrue(view.you.floor.showsWrongFloorBanner)
        XCTAssertEqual(view.players.first?.floorId, "L2")
    }

    func testTagAnnouncementMapsWrongFloor() {
        let event = LiveEventDTO(
            seq: 77,
            type: "wrong_floor",
            text: "ignored",
            tone: "danger",
            playerId: nil,
            announcement: "player_tagged_wrong_floor",
            subjectName: "Sam"
        )
        let announcement = TagAnnouncement(event: event, blockList: PlayerBlockList())
        XCTAssertEqual(announcement?.text, "Sam was tagged on the wrong floor!")
    }

    @MainActor
    func testApplyViewSetsWrongFloorSituation() {
        let store = AppStore.makePreview()
        var view = Fixtures.liveView(phase: .active, role: .hider)
        view.you.floor = FloorDTO(phase: "warning", remainingS: 12)
        store.match = MatchHandle(snapshot: view, qrToken: nil)
        store.apply(view)
        XCTAssertEqual(store.situation, .wrongFloor)
        view.you.bounds = BoundsDTO(phase: "warning", remainingS: 10)
        store.apply(view)
        XCTAssertEqual(store.situation, .outOfBounds)
    }

    func testRulePresetsMatchSchemaBoundsAndRoundTrip() {
        let schemaModules = ModuleForm.offlineModules()
        let winRow = schemaModules.first { $0.id == "win" }?.rows.first { $0.id == "time_limit" }
        let hsRow = schemaModules.first { $0.id == "head_start" }?.rows.first { $0.id == "duration" }
        let pingRow = schemaModules.first { $0.id == "reveal_fuzzy" }?.rows.first { $0.id == "interval" }

        for preset in RulePreset.allCases {
            var modules = schemaModules
            preset.apply(to: &modules)
            XCTAssertEqual(RulePreset.matching(modules: modules), preset)

            if case let .stepper(min, max, step, _, _) = winRow?.control {
                let val = Double(preset.roundMinutes)
                XCTAssertTrue(val >= min && val <= max)
                XCTAssertEqual((val - min).truncatingRemainder(dividingBy: step), 0, accuracy: 0.001)
            } else {
                XCTFail("Expected win.time_limit stepper")
            }
            if case let .stepper(min, max, step, _, _) = hsRow?.control {
                let val = Double(preset.headStartSeconds)
                XCTAssertTrue(val >= min && val <= max)
                XCTAssertEqual((val - min).truncatingRemainder(dividingBy: step), 0, accuracy: 0.001)
            } else {
                XCTFail("Expected head_start.duration stepper")
            }
            if case let .stepper(min, max, step, _, _) = pingRow?.control {
                let val = Double(preset.pingSeconds)
                XCTAssertTrue(val >= min && val <= max)
                XCTAssertEqual((val - min).truncatingRemainder(dividingBy: step), 0, accuracy: 0.001)
            } else {
                XCTFail("Expected reveal_fuzzy.interval stepper")
            }
        }

        var custom = schemaModules
        if let idx = custom.firstIndex(where: { $0.id == "win" }),
           let rIdx = custom[idx].rows.firstIndex(where: { $0.id == "time_limit" }) {
            custom[idx].rows[rIdx].number = 45
        }
        XCTAssertNil(RulePreset.matching(modules: custom))
    }

    func testLockedModulesHaveNoMasterSwitchAndRevealHidesFuzzWhenPrecise() {
        let modules = ModuleForm.offlineModules()
        XCTAssertNil(modules.first { $0.id == "tag_policy" }, "Tag card is hidden; pairing stays 30 m in engine")
        for id in ["win", "points", "zone_policy", "reveal_fuzzy"] {
            let module = modules.first { $0.id == id }
            XCTAssertEqual(module?.locked, true, id)
            XCTAssertEqual(module?.tracksEnabled, false, id)
        }
        XCTAssertEqual(modules.first { $0.id == "power_ups" }?.locked, false)
        XCTAssertNotNil(modules.first { $0.id == "power_ups" }?.rows.first { $0.id == "scan_cost" })
        XCTAssertNotNil(modules.first { $0.id == "power_ups" }?.rows.first { $0.id == "scan_radius_m" })
        XCTAssertNotNil(modules.first { $0.id == "power_ups" }?.rows.first { $0.id == "scan_count" })
        XCTAssertNotNil(modules.first { $0.id == "zone_policy" }?.rows.first { $0.id == "safe_remove_after" })
        XCTAssertNotNil(modules.first { $0.id == "zone_policy" }?.rows.first { $0.id == "safe_visit" })
        var edited = modules
        if let mIdx = edited.firstIndex(where: { $0.id == "reveal_fuzzy" }),
           let rIdx = edited[mIdx].rows.firstIndex(where: { $0.id == "location_mode" }),
           case let .options(_, values) = edited[mIdx].rows[rIdx].control,
           let precise = values.firstIndex(of: "precise") {
            edited[mIdx].rows[rIdx].choice = precise
        }
        XCTAssertFalse(RevealFormVisibility.shows(rowID: "fuzz", modules: edited))
        XCTAssertFalse(RevealFormVisibility.shows(rowID: "hints_enabled", modules: edited))
        XCTAssertTrue(RevealFormVisibility.shows(rowID: "interval", modules: edited))
        if let mIdx = edited.firstIndex(where: { $0.id == "reveal_fuzzy" }),
           let rIdx = edited[mIdx].rows.firstIndex(where: { $0.id == "location_mode" }),
           case let .options(_, values) = edited[mIdx].rows[rIdx].control,
           let hotCold = values.firstIndex(of: "hot_cold") {
            edited[mIdx].rows[rIdx].choice = hotCold
        }
        XCTAssertFalse(RevealFormVisibility.shows(rowID: "fuzz", modules: edited))
        XCTAssertFalse(RevealFormVisibility.shows(rowID: "persistence", modules: edited))
        XCTAssertFalse(RevealFormVisibility.shows(rowID: "hints_enabled", modules: edited))
        XCTAssertTrue(RevealFormVisibility.shows(rowID: "hints_interval", modules: edited))
        XCTAssertEqual(
            RevealFormVisibility.help(rowID: "hints_enabled", modules: edited),
            "Hints are always on in Hot/cold."
        )
        let offline = ModuleForm.offlineModules()
        XCTAssertEqual(
            RevealFormVisibility.help(rowID: "hints_enabled", modules: offline),
            "Hints are on with Fuzzy."
        )
        XCTAssertNotNil(offline.first { $0.id == "reveal_fuzzy" }?.rows.first { $0.id == "location_mode" }?.help)
        XCTAssertNotNil(offline.first { $0.id == "power_ups" }?.rows.first { $0.id == "tracker_enabled" }?.help)
    }

    func testSeekerRevealOffHidesRowsAndFuzzyShowsFuzz() {
        let modules = ModuleForm.offlineModules()
        let card = modules.first { $0.id == "reveal_seekers" }
        XCTAssertEqual(card?.locked, true)
        XCTAssertEqual(card?.title, "Seeker reveal")
        XCTAssertTrue(
            RevealFormVisibility.shows(rowID: "location_mode", moduleID: "reveal_seekers", modules: modules)
        )
        XCTAssertFalse(RevealFormVisibility.shows(rowID: "fuzz", moduleID: "reveal_seekers", modules: modules))
        XCTAssertFalse(RevealFormVisibility.shows(rowID: "interval", moduleID: "reveal_seekers", modules: modules))
        XCTAssertFalse(
            RevealFormVisibility.shows(rowID: "hints_enabled", moduleID: "reveal_seekers", modules: modules)
        )
        var edited = modules
        if let mIdx = edited.firstIndex(where: { $0.id == "reveal_seekers" }),
           let rIdx = edited[mIdx].rows.firstIndex(where: { $0.id == "location_mode" }),
           case let .options(_, values) = edited[mIdx].rows[rIdx].control,
           let fuzzy = values.firstIndex(of: "fuzzy") {
            edited[mIdx].rows[rIdx].choice = fuzzy
        }
        XCTAssertTrue(RevealFormVisibility.shows(rowID: "fuzz", moduleID: "reveal_seekers", modules: edited))
        XCTAssertTrue(RevealFormVisibility.shows(rowID: "interval", moduleID: "reveal_seekers", modules: edited))
    }

    func testSeekerPingClockIsHiderOnly() {
        let timers = TimersDTO(
            headStartS: 60,
            timeLimitS: 1800,
            revealIntervalS: 60,
            nextRevealInS: 40,
            zone: nil,
            seekerRevealIntervalS: 120,
            nextSeekerRevealInS: 90
        )
        let hider = PlayerViewDTO(
            gameId: UUID(),
            joinCode: "TACO42",
            phase: .active,
            phaseRemainingS: nil,
            gameElapsedS: 30,
            timeLimitRemainingS: 900,
            timers: timers,
            you: YouDTO(
                playerId: UUID(),
                role: .hider,
                status: .active,
                isHost: false,
                bounds: BoundsDTO(phase: "inside", remainingS: nil),
                safeZone: nil,
                points: 0
            ),
            players: [],
            reveals: [],
            banners: [],
            result: nil
        )
        let hiderClock = PhaseClock(snapshot: hider, paused: false)
        XCTAssertEqual(hiderClock.pingClock, "0:40")
        XCTAssertEqual(hiderClock.seekerPingClock, "1:30")

        var seeker = hider
        seeker.you.role = .seeker
        let seekerClock = PhaseClock(snapshot: seeker, paused: false)
        XCTAssertEqual(seekerClock.pingClock, "0:40")
        XCTAssertNil(seekerClock.seekerPingClock)

        var off = hider
        off.timers = TimersDTO(
            headStartS: 60,
            timeLimitS: 1800,
            revealIntervalS: 60,
            nextRevealInS: 40,
            zone: nil
        )
        XCTAssertNil(PhaseClock(snapshot: off, paused: false).seekerPingClock)
    }

    func testPresetOverridesGatesZoneShrinkToCircleArenas() {
        var modules = ModuleForm.offlineModules()
        if let idx = modules.firstIndex(where: { $0.id == "zone_shrink" }) {
            modules[idx].enabled = true
        }
        let polygonArena = Arena.sampleSquare()
        let polyOverrides = PresetOverrides.from(modules: modules, arena: polygonArena)
        XCTAssertEqual(polyOverrides["zone_shrink"]?["enabled"], .bool(false))

        let circleArena = Arena(
            id: UUID(),
            name: "Circle",
            boundary: polygonArena.boundary,
            zones: [],
            boundaryCircle: CircleBoundary(
                center: GeoPoint(latitude: 40.66, longitude: -73.97),
                radiusMeters: 250
            )
        )
        let circleOverrides = PresetOverrides.from(modules: modules, arena: circleArena)
        XCTAssertEqual(circleOverrides["zone_shrink"]?["enabled"], .bool(true))
    }

    func testLobbyRulesSummaryFormatsTimers() {
        let plain = TimersDTO(headStartS: 60, timeLimitS: 1800, revealIntervalS: 60, nextRevealInS: 60, zone: nil)
        XCTAssertEqual(RulesSummary.line(timers: plain), "30 min · 1:00 head start · 1:00 pings")

        let shrinking = TimersDTO(
            headStartS: 30,
            timeLimitS: 900,
            revealIntervalS: 40,
            nextRevealInS: 40,
            zone: ZoneTimerDTO(radiusM: 250, nextRadiusM: 187.5, shrinksInS: 330)
        )
        XCTAssertEqual(
            RulesSummary.line(timers: shrinking),
            "15 min · 0:30 head start · 0:40 pings · Zone shrinks"
        )
    }

    func testCircleRingMatchesServerGoldenVertices() {
        let center = GeoPoint(latitude: 40.6616, longitude: -73.9688)
        let ring = ArenaEditorModel.circleRing(center: center, radiusMeters: 200.0)
        XCTAssertEqual(ring.count, 64)
        XCTAssertEqual(ring[0].latitude, 40.663396622350, accuracy: 1e-10)
        XCTAssertEqual(ring[0].longitude, -73.968800000000, accuracy: 1e-10)
        XCTAssertEqual(ring[16].latitude, 40.661600000000, accuracy: 1e-10)
        XCTAssertEqual(ring[16].longitude, -73.966431570597, accuracy: 1e-10)
        XCTAssertEqual(ring[32].latitude, 40.659803377650, accuracy: 1e-10)
        XCTAssertEqual(ring[32].longitude, -73.968800000000, accuracy: 1e-10)
        XCTAssertEqual(ring[48].latitude, 40.661600000000, accuracy: 1e-10)
        XCTAssertEqual(ring[48].longitude, -73.971168429403, accuracy: 1e-10)
    }

    func testCirclePlayAreaToolSetsBoundaryRefusesPolygonDropAndClearsWithUndo() {
        let editor = ArenaEditorModel()
        editor.tool = .playCircle
        let center = Fixtures.meters(x: 200, y: 200)
        let edge = Fixtures.meters(x: 200, y: 400)
        editor.addMapPoint(center)
        XCTAssertTrue(editor.hasPendingPlayCircleCenter)
        XCTAssertNil(editor.boundaryCircle)

        editor.addMapPoint(edge)
        XCTAssertFalse(editor.hasPendingPlayCircleCenter)
        XCTAssertEqual(editor.boundary.vertices.count, 64)
        XCTAssertEqual(editor.boundaryCircle?.center, center)
        XCTAssertEqual(editor.boundaryCircle?.radiusMeters ?? 0, 200, accuracy: 0.5)
        XCTAssertTrue(editor.issues.isEmpty)

        // Switching to polygon and dropping must NOT silently convert or mutate the circle.
        editor.tool = .playArea
        editor.addMapPoint(Fixtures.meters(x: 300, y: 300))
        XCTAssertNotNil(editor.boundaryCircle)
        XCTAssertEqual(editor.boundary.vertices.count, 64)
        XCTAssertNotNil(editor.notice)

        // Clear and undo.
        editor.clearPlayArea()
        XCTAssertNil(editor.boundaryCircle)
        XCTAssertTrue(editor.boundary.vertices.isEmpty)
        editor.undo()
        XCTAssertNotNil(editor.boundaryCircle)
        XCTAssertEqual(editor.boundary.vertices.count, 64)

        // Out-of-range circle radius fails validation.
        let small = ArenaEditorModel()
        small.tool = .playCircle
        small.addMapPoint(Fixtures.meters(x: 0, y: 0))
        small.addMapPoint(Fixtures.meters(x: 0, y: 10))
        XCTAssertTrue(small.issues.contains(.playAreaRadiusInvalid))
    }

    @MainActor
    func testAppStoreMapsPlayCircleToolAndSavesBoundaryCircle() async {
        let fake = FakeGameService(arenas: [])
        let store = AppStore(service: fake)
        store.beginNewArena()
        store.editor.name = "Circle Meadow"
        store.tool = .playCircle
        store.drop(at: VisualPoint(latitude: 40.6616, longitude: -73.9688))
        XCTAssertNotNil(store.draftCircleCenter)
        store.drop(at: VisualPoint(latitude: 40.6634, longitude: -73.9688))
        XCTAssertNotNil(store.draftBoundaryCircle)
        XCTAssertEqual(store.draftBoundary.count, 64)
        store.saveArena()
        let deadline = Date().addingTimeInterval(3)
        while fake.storedArenas.isEmpty && Date() < deadline {
            try? await Task.sleep(for: .milliseconds(25))
        }
        XCTAssertNotNil(fake.storedArenas.last?.boundaryCircle)
        XCTAssertEqual(fake.storedArenas.last?.boundary.vertices.count, 64)
    }

    func testPhaseClockProgressHeadStartActiveAndDistances() {
        let hsView = PlayerViewDTO(
            gameId: UUID(),
            joinCode: "TACO42",
            phase: .headStart,
            phaseRemainingS: 45,
            gameElapsedS: 15,
            timeLimitRemainingS: 1785,
            timers: TimersDTO(
                headStartS: 60,
                timeLimitS: 1800,
                revealIntervalS: 60,
                nextRevealInS: 45,
                zone: ZoneTimerDTO(radiusM: 420, nextRadiusM: 315, shrinksInS: 345)
            ),
            you: YouDTO(
                playerId: UUID(),
                role: .seeker,
                status: .active,
                isHost: true,
                bounds: BoundsDTO(phase: "inside", remainingS: nil),
                safeZone: nil,
                points: 100
            ),
            players: [],
            reveals: [],
            banners: [],
            result: nil
        )
        let usClock = PhaseClock(snapshot: hsView, paused: false, locale: Locale(identifier: "en_US"))
        XCTAssertEqual(usClock.primaryLabel, "Head start")
        XCTAssertEqual(usClock.primaryClock, "0:45")
        XCTAssertEqual(usClock.primaryProgress, 0.25, accuracy: 0.001)
        XCTAssertEqual(usClock.pingClock, "0:45")
        XCTAssertEqual(usClock.pingProgress, 0.25, accuracy: 0.001)
        XCTAssertEqual(usClock.zoneLine, "Zone 0.26 mi · shrinks in 5:45")

        let metricClock = PhaseClock(snapshot: hsView, paused: false, locale: Locale(identifier: "en_GB"))
        XCTAssertEqual(metricClock.zoneLine, "Zone 420 m · shrinks in 5:45")

        var activeView = hsView
        activeView.phase = .active
        activeView.phaseRemainingS = nil
        activeView.timeLimitRemainingS = 900
        activeView.timers = TimersDTO(
            headStartS: 60,
            timeLimitS: 1800,
            revealIntervalS: 60,
            nextRevealInS: 12,
            zone: ZoneTimerDTO(radiusM: 310, nextRadiusM: 259, shrinksInS: 42)
        )
        let activeUS = PhaseClock(snapshot: activeView, paused: false, locale: Locale(identifier: "en_US"))
        XCTAssertEqual(activeUS.primaryLabel, "Time left")
        XCTAssertEqual(activeUS.primaryClock, "15:00")
        XCTAssertEqual(activeUS.primaryProgress, 0.5, accuracy: 0.001)
        XCTAssertEqual(activeUS.pingClock, "0:12")
        XCTAssertEqual(activeUS.pingProgress, 0.8, accuracy: 0.001)
        XCTAssertEqual(activeUS.zoneLine, "Zone 0.19 mi → 850 ft in 0:42")

        let pausedClock = PhaseClock(snapshot: activeView, paused: true, locale: Locale(identifier: "en_US"))
        XCTAssertEqual(pausedClock.primaryLabel, "Paused")
    }

    @MainActor
    func testLiveUpdateFiltersNoiseAndExpiresAfterFourSeconds() {
        let store = AppStore.makePreview()
        let t0 = Date(timeIntervalSince1970: 1_000)

        store.recordLiveEvent(
            LiveEventDTO(
                seq: 1, type: "started", text: "The hunt is on.", tone: "info",
                playerId: nil, announcement: nil, subjectName: nil
            ),
            now: t0
        )
        store.recordLiveEvent(
            LiveEventDTO(
                seq: 2, type: "player_joined", text: "Riley joined.", tone: "info",
                playerId: nil, announcement: nil, subjectName: nil
            ),
            now: t0
        )
        store.recordLiveEvent(
            LiveEventDTO(
                seq: 3, type: "location", text: "", tone: "info",
                playerId: nil, announcement: nil, subjectName: nil
            ),
            now: t0
        )
        XCTAssertNil(store.alerts.current)

        store.recordLiveEvent(
            LiveEventDTO(
                seq: 4, type: "zone_warning", text: "Zone shrinks to 250 m in 1 min.", tone: "warning",
                playerId: nil, announcement: nil, subjectName: nil
            ),
            now: t0
        )
        XCTAssertEqual(store.alerts.current?.text, "Zone shrinks to 250 m in 1 min.")
        XCTAssertEqual(store.alerts.current?.tone, "warning")

        store.clearExpiredLiveUpdate(now: t0.addingTimeInterval(3.9))
        XCTAssertNotNil(store.alerts.current)

        store.clearExpiredLiveUpdate(now: t0.addingTimeInterval(4))
        XCTAssertNil(store.alerts.current)
    }

    @MainActor
    func testYourOwnLastFixAlertIsNotShownButAnotherPlayersIs() {
        let store = AppStore.makePreview()
        let view = Fixtures.liveView(elapsed: 10, nextReveal: 30, role: .hider)
        store.apply(view)
        let me = view.you.playerId
        let t0 = Date(timeIntervalSince1970: 1_000)

        store.recordLiveEvent(
            LiveEventDTO(
                seq: 30, type: "final_ping", text: "Casey sent a last fix.", tone: "safety",
                playerId: me, announcement: nil, subjectName: nil
            ),
            now: t0
        )
        XCTAssertNil(store.alerts.current)

        store.recordLiveEvent(
            LiveEventDTO(
                seq: 31, type: "final_ping", text: "Riley sent a last fix.", tone: "safety",
                playerId: UUID(), announcement: nil, subjectName: nil
            ),
            now: t0
        )
        XCTAssertEqual(store.alerts.current?.text, "Riley sent a last fix.")
    }

    @MainActor
    func testALowerPriorityEventWaitsBehindATagAlertInsteadOfBeingSkipped() {
        let store = AppStore.makePreview()
        let t0 = Date(timeIntervalSince1970: 1_000)

        store.recordLiveEvent(
            LiveEventDTO(
                seq: 10, type: "out_of_bounds", text: "Casey is out of bounds.", tone: "danger",
                playerId: nil, announcement: nil, subjectName: nil
            ),
            now: t0
        )
        store.recordLiveEvent(
            LiveEventDTO(
                seq: 11, type: "zone_warning", text: "Zone shrinks soon.", tone: "warning",
                playerId: nil, announcement: nil, subjectName: nil
            ),
            now: t0.addingTimeInterval(1)
        )

        XCTAssertEqual(store.alerts.current?.text, "Casey is out of bounds.")
        XCTAssertEqual(store.alerts.queued.map(\.text), ["Zone shrinks soon."])

        store.clearExpiredLiveUpdate(now: t0.addingTimeInterval(4))
        XCTAssertEqual(store.alerts.current?.text, "Zone shrinks soon.")

        store.clearExpiredLiveUpdate(now: t0.addingTimeInterval(8))
        XCTAssertNil(store.alerts.current)
    }

    @MainActor
    func testPingFlashWaitsBehindAHigherPriorityAlertThenPlays() {
        let store = AppStore.makePreview()
        let t0 = Date(timeIntervalSince1970: 1_000)

        store.recordLiveEvent(
            LiveEventDTO(
                seq: 20, type: "tag", text: "Riley was tagged.", tone: "danger",
                playerId: nil, announcement: nil, subjectName: nil
            ),
            now: t0
        )
        store.apply(Fixtures.liveView(elapsed: 59, nextReveal: 1, role: .hider), now: t0)
        store.apply(Fixtures.liveView(elapsed: 60, nextReveal: 60, role: .hider), now: t0.addingTimeInterval(1))

        // The tag alert has the slot, so the flash has not started yet.
        XCTAssertNil(store.pingPulse)
        XCTAssertEqual(store.alerts.queued.count, 1)

        store.clearExpiredLiveUpdate(now: t0.addingTimeInterval(4))
        XCTAssertEqual(store.pingPulse?.role, .hider)
    }

    @MainActor
    func testTagAnnouncementsFilterCopyAndQueueFIFOForTwoSeconds() {
        let store = AppStore.makePreview()
        store.screen = .live
        let t0 = Date(timeIntervalSince1970: 2_000)

        store.recordLiveEvent(
            LiveEventDTO(
                seq: 50,
                type: "zone_warning",
                text: "Return to the play area.",
                tone: "warning",
                playerId: nil,
                announcement: nil,
                subjectName: nil
            ),
            now: t0
        )
        XCTAssertNil(store.tagAnnouncement)
        XCTAssertEqual(store.alerts.current?.text, "Return to the play area.")

        store.recordLiveEvent(
            LiveEventDTO(
                seq: 51,
                type: "tag",
                text: "Existing event prose remains unchanged.",
                tone: "danger",
                playerId: nil,
                announcement: "player_tagged",
                subjectName: "Riley"
            ),
            now: t0
        )
        store.recordLiveEvent(
            LiveEventDTO(
                seq: 52,
                type: "out_of_bounds",
                text: "Existing OOB prose remains unchanged.",
                tone: "danger",
                playerId: nil,
                announcement: "player_tagged_out_of_bounds",
                subjectName: "Morgan"
            ),
            now: t0.addingTimeInterval(0.1)
        )

        XCTAssertEqual(store.tagAnnouncement?.id, 51)
        XCTAssertEqual(store.tagAnnouncement?.text, "Riley was tagged!")

        store.clearExpiredTagAnnouncement(now: t0.addingTimeInterval(1.99))
        XCTAssertEqual(store.tagAnnouncement?.id, 51)
        store.clearExpiredTagAnnouncement(now: t0.addingTimeInterval(2))
        XCTAssertEqual(store.tagAnnouncement?.id, 52)
        XCTAssertEqual(store.tagAnnouncement?.text, "Morgan was tagged out of bounds!")

        store.clearExpiredTagAnnouncement(now: t0.addingTimeInterval(3.99))
        XCTAssertEqual(store.tagAnnouncement?.id, 52)
        store.clearExpiredTagAnnouncement(now: t0.addingTimeInterval(4))
        XCTAssertNil(store.tagAnnouncement)
    }

    @MainActor
    func testTagAnnouncementDoesNotQueueOutsideLiveScreenOrTwiceForASequence() {
        let store = AppStore.makePreview()
        let event = LiveEventDTO(
            seq: 60,
            type: "tag",
            text: "Riley was tagged.",
            tone: "danger",
            playerId: nil,
            announcement: "player_tagged",
            subjectName: "Riley"
        )

        store.screen = .lobby
        store.recordLiveEvent(event)
        XCTAssertNil(store.tagAnnouncement)

        store.screen = .results
        store.recordLiveEvent(event)
        XCTAssertNil(store.tagAnnouncement)

        store.screen = .live
        store.recordLiveEvent(event)
        store.recordLiveEvent(event)
        XCTAssertEqual(store.tagAnnouncement?.id, 60)
        XCTAssertTrue(store.pendingTagAnnouncements.isEmpty)
    }

    func testDockChromeShowsWaitingCardDuringHeadStartEvenWhenOutOfBounds() {
        let seekerWaiting = DockChrome.state(phase: .headStart, role: .seeker, remainingS: 124)
        XCTAssertEqual(
            seekerWaiting,
            .headStartWaiting(title: "Hiders are hiding", subtitle: "You're out in 2:04")
        )

        let hiderWaiting = DockChrome.state(phase: .headStart, role: .hider, remainingS: 45)
        XCTAssertEqual(
            hiderWaiting,
            .headStartWaiting(title: "Hide!", subtitle: "Seekers are released in 0:45")
        )

        XCTAssertEqual(DockChrome.state(phase: .active, role: .seeker, remainingS: nil), .activeTagging)
        XCTAssertEqual(DockChrome.state(phase: .active, role: .hider, remainingS: nil), .activeHider)
        XCTAssertEqual(
            DockChrome.state(phase: .active, role: .unassigned, remainingS: nil),
            .headStartWaiting(title: "Waiting for a team", subtitle: "The host has not put you on a team yet")
        )

        let heldOutside = DockChrome.state(
            phase: .headStart,
            role: .seeker,
            remainingS: 60,
            spawnHolding: true,
            seekerOutsideSpawn: true
        )
        XCTAssertEqual(
            heldOutside,
            .headStartWaiting(
                title: "Get in the spawn zone",
                subtitle: "The countdown starts when every seeker is inside"
            )
        )
        let heldInside = DockChrome.state(
            phase: .headStart,
            role: .seeker,
            remainingS: 60,
            spawnHolding: true,
            seekerOutsideSpawn: false
        )
        XCTAssertEqual(
            heldInside,
            .headStartWaiting(
                title: "Waiting on seekers",
                subtitle: "The countdown starts when every seeker is inside"
            )
        )
    }

    @MainActor
    func testFlashlightTogglesAndAutoTurnsOffOnLifecycleEvents() {
        let torch = FakeTorch()
        let store = AppStore(service: FakeGameService(), torch: torch)
        store.signInPreview()
        store.createMatch(arenaID: Arena.sampleSquare().id, presetID: "classic")
        store.randomizeRoles(seekerCount: 1)
        _ = store.startMatch()

        store.toggleFlashlight()
        XCTAssertTrue(store.flashlightOn)
        XCTAssertEqual(torch.calls, [true])

        store.handleScenePhase(isBackground: true)
        XCTAssertFalse(store.flashlightOn)
        XCTAssertEqual(torch.calls, [true, false])

        store.toggleFlashlight()
        XCTAssertTrue(store.flashlightOn)
        store.leaveMatchThenHome()
        XCTAssertFalse(store.flashlightOn)

        store.toggleFlashlight()
        XCTAssertTrue(store.flashlightOn)
        store.signOut()
        XCTAssertFalse(store.flashlightOn)

        let brokenTorch = FakeTorch()
        brokenTorch.errorToThrow = TorchError.unavailable
        let brokenStore = AppStore(service: FakeGameService(), torch: brokenTorch)
        brokenStore.toggleFlashlight()
        XCTAssertFalse(brokenStore.flashlightOn)
        XCTAssertEqual(brokenStore.note, TorchError.unavailable.localizedDescription)

        brokenStore.tapVoicePlaceholder()
        XCTAssertEqual(brokenStore.note, "Voice is coming soon.")
    }

    func testRevealPaletteIsStableAndNotAZoneColor() {
        let id = UUID(uuidString: "AB000000-0000-0000-0000-000000000000")!
        XCTAssertEqual(RevealPalette.index(for: id), RevealPalette.index(for: id))
        XCTAssertEqual(RevealPalette.index(for: id), 0xAB % 6)
        let first = RevealPalette.index(for: id)
        let second = RevealPalette.index(for: UUID())
        XCTAssertTrue((0..<6).contains(first))
        XCTAssertTrue((0..<6).contains(second))
    }

    @MainActor
    func testLiveZonesDoNotIncludeReveals() {
        let store = AppStore.makePreview()
        let revealID = UUID()
        store.match = MatchHandle(
            snapshot: PlayerViewDTO(
                gameId: UUID(),
                joinCode: "TACO42",
                phase: .active,
                phaseRemainingS: nil,
                gameElapsedS: 10,
                timeLimitRemainingS: 1000,
                timers: nil,
                you: YouDTO(
                    playerId: UUID(),
                    role: .seeker,
                    status: .active,
                    isHost: true,
                    bounds: BoundsDTO(phase: "inside", remainingS: nil),
                    safeZone: nil,
                    points: 0
                ),
                players: [],
                reveals: [
                    RevealDTO(
                        revealId: revealID,
                        playerId: UUID(),
                        lat: 40.66,
                        lon: -73.96,
                        radiusM: 30,
                        expiresInS: 8,
                        displayName: "Riley"
                    )
                ],
                banners: [],
                result: nil
            ),
            qrToken: nil
        )
        XCTAssertFalse(store.liveZones.contains { $0.id == revealID.uuidString })
        XCTAssertEqual(store.liveReveals.first?.name, "Riley")
        XCTAssertEqual(store.liveReveals.first?.radiusMeters, 30)
    }

    func testAssignedTargetLineResolvesName() throws {
        let youId = UUID()
        let targetId = UUID()
        let json = """
        {
          "game_id": "00000000-0000-0000-0000-000000000011",
          "join_code": "RING42",
          "phase": "active",
          "game_elapsed_s": 10,
          "time_limit_remaining_s": 1800,
          "you": {
            "player_id": "\(youId.uuidString)",
            "role": "seeker",
            "status": "active",
            "is_host": true,
            "bounds": {"phase": "inside", "remaining_s": null},
            "points": 50,
            "current_target_id": "\(targetId.uuidString)"
          },
          "players": [
            {
              "player_id": "\(targetId.uuidString)",
              "display_name": "Jordan",
              "role": "hider",
              "status": "active",
              "is_host": false
            }
          ],
          "reveals": [],
          "banners": [],
          "result": null
        }
        """
        let view = try JSONDecoder().decode(PlayerViewDTO.self, from: Data(json.utf8))
        XCTAssertEqual(LiveHUD.assignedTargetLine(snapshot: view), "Target: Jordan")
    }

    func testEffectLinesShowShieldRemainingForSelfAndOthers() throws {
        let youId = UUID()
        let otherId = UUID()
        let json = """
        {
          "game_id": "00000000-0000-0000-0000-000000000010",
          "join_code": "TACO42",
          "phase": "active",
          "phase_remaining_s": null,
          "game_elapsed_s": 40,
          "time_limit_remaining_s": 1760,
          "you": {
            "player_id": "\(youId.uuidString)",
            "role": "seeker",
            "status": "active",
            "is_host": true,
            "bounds": {"phase": "inside", "remaining_s": null},
            "safe_zone": null,
            "points": 100,
            "effects": [],
            "effect_remaining": {}
          },
          "players": [],
          "reveals": [],
          "banners": [],
          "result": null,
          "active_effects": [
            {
              "type": "shield",
              "owner_id": "\(otherId.uuidString)",
              "display_name": "Riley",
              "remaining_s": 18
            },
            {
              "type": "shield",
              "owner_id": "\(youId.uuidString)",
              "display_name": "Casey",
              "remaining_s": 12
            }
          ]
        }
        """
        let view = try JSONDecoder().decode(PlayerViewDTO.self, from: Data(json.utf8))
        XCTAssertEqual(view.activeEffects?.count, 2)
        let lines = LiveHUD.effectLines(snapshot: view, leadS: 0)
        XCTAssertEqual(lines.map(\.text), ["Shield · Riley · 0:18", "Shield 0:12"])
        let later = LiveHUD.effectLines(snapshot: view, leadS: 5)
        XCTAssertEqual(later.map(\.text), ["Shield · Riley · 0:13", "Shield 0:07"])
    }

    @MainActor
    func testPauseIsOnlyTheClockLabel() {
        XCTAssertEqual(LiveHUDLayout.clockPointSize, 20)
        XCTAssertFalse(LiveHUDLayout.showsSecondColumn)
        XCTAssertFalse(PauseChrome.shouldToast(eventTitle: "paused"))
        XCTAssertTrue(PauseChrome.shouldToast(eventTitle: "resumed"))
        XCTAssertTrue(PauseChrome.shouldToast(eventTitle: "zone_warning"))

        let store = AppStore.makePreview()
        store.recordLiveEvent(
            LiveEventDTO(
                seq: 70,
                type: "paused",
                text: "The host stopped the clock.",
                tone: "info",
                playerId: nil,
                announcement: nil,
                subjectName: nil
            ),
            now: Date(timeIntervalSince1970: 2_000)
        )
        XCTAssertNil(store.alerts.current)
    }
}

private final class FakeTorch: TorchControlling {
    var isAvailable: Bool = true
    var calls: [Bool] = []
    var errorToThrow: Error?

    func setOn(_ on: Bool) throws {
        if let errorToThrow {
            throw errorToThrow
        }
        calls.append(on)
    }
}
