import MapKit
import SwiftUI

/// Shared map chrome for the live game and the arena editor.
struct HuntMap: View {
    /// Bottom inset for controls floating over the map, so they sit above the
    /// Apple Maps logo and Legal link that MapKit draws in the bottom-leading corner.
    static let attributionClearance: CGFloat = 36

    var boundary: [VisualPoint]
    var boundaryCircle: CircleBoundary? = nil
    var zones: [VisualZone]
    var reveals: [MapReveal] = []
    var footprintTrail: [VisualPoint] = []
    var people: [VisualPlayer]
    var showHiders: Bool
    var showSeekers: Bool
    var fuzzyHiders: Bool
    var region: MKCoordinateRegion
    var pendingVertices: [VisualPoint] = []
    var pendingCircleCenter: VisualPoint? = nil
    var pendingCircleRadiusMeters: Double? = nil
    var highlightedEdge: (VisualPoint, VisualPoint)? = nil
    var homeCoordinate: CLLocationCoordinate2D? = nil
    /// Bumped once after the location sheet is answered so the camera leaves the fallback.
    var frameID: Int = 0
    var onDrop: ((VisualPoint) -> Void)?
    var onCrosshair: ((VisualPoint) -> Void)? = nil
    var emphasizeSpawn: Bool = false
    var glidePeople: Bool = false
    var zoneShrink: ZoneShrinkClock? = nil
    var scopeAim: ScopeAimOverlay? = nil
    /// When true, safe zones fade so lockdown reads on the map.
    var lockdownActive: Bool = false
    /// Reveal/ping interval for stale pin dimming (same clock as fix bars).
    var pingIntervalS: Int = PinStaleness.defaultPingIntervalS
    /// Optional mall / indoor floor metadata from the server arena snapshot.
    var floors: [ArenaFloor] = []
    var defaultFloorId: String? = nil
    /// API origin used to resolve demo overlay assets such as `hide42_l1`.
    var overlayBaseURL: URL? = nil
    /// When set, floor switches update the reporter pick (live game). Nil uses local map-only state.
    var reportedFloorId: Binding<String?>? = nil

    @State private var position: MapCameraPosition = .automatic
    @State private var selectedFloorId: String?
    @State private var floorPlanImage: UIImage?
    @State private var loadedFloorPlanKey: String?
    @State private var crosshair = VisualPoint(latitude: 40.6616, longitude: -73.9688)
    @State private var glide = PlayerGlide()
    @State private var safeDim: Double = 0
    @State private var glideAnimating = false
    @State private var settleTask: Task<Void, Never>?

    private var animates: Bool {
        glideAnimating || zoneShrink != nil || safeDim > 0 || lockdownActive || scopeAim != nil
    }
    /// Keep the timeline running while people are on the map so stale pins dim over time.
    private var needsClock: Bool { animates || !people.isEmpty }

    private var floorSelection: Binding<String?> {
        if let reportedFloorId {
            return reportedFloorId
        }
        return $selectedFloorId
    }

    private var activeFloor: ArenaFloor? {
        guard !floors.isEmpty else { return nil }
        if let picked = floorSelection.wrappedValue,
           let match = floors.first(where: { $0.id == picked }) {
            return match
        }
        if let defaultFloorId, let match = floors.first(where: { $0.id == defaultFloorId }) {
            return match
        }
        return floors.first
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !needsClock)) { timeline in
            mapContent(now: timeline.date)
        }
        .onAppear {
            glide.retarget(people, now: Date())
            safeDim = lockdownActive ? 1 : 0
            markGlideNeedsFrames()
        }
        .onChange(of: people) { _, updated in
            glide.retarget(updated, now: Date())
            markGlideNeedsFrames()
        }
        .onChange(of: lockdownActive) { _, active in
            withAnimation(.easeInOut(duration: 0.75)) {
                safeDim = active ? 1 : 0
            }
        }
        .onAppear {
            if floorSelection.wrappedValue == nil {
                floorSelection.wrappedValue = defaultFloorId ?? floors.first?.id
            }
            loadFloorPlanIfNeeded()
        }
        .onChange(of: floors) { _, _ in
            if floorSelection.wrappedValue == nil {
                floorSelection.wrappedValue = defaultFloorId ?? floors.first?.id
            }
            loadFloorPlanIfNeeded()
        }
        .onChange(of: floorSelection.wrappedValue) { _, _ in
            loadFloorPlanIfNeeded()
        }
        .onChange(of: defaultFloorId) { _, id in
            if floorSelection.wrappedValue == nil {
                floorSelection.wrappedValue = id ?? floors.first?.id
            }
        }
    }

    private func loadFloorPlanIfNeeded() {
        guard let overlay = activeFloor?.overlay,
              let base = overlayBaseURL,
              let url = FloorOverlayAssets.imageURL(asset: overlay.asset, apiBase: base)
        else {
            floorPlanImage = nil
            loadedFloorPlanKey = nil
            return
        }
        let cacheKey = "\(floorSelection.wrappedValue ?? "")-\(url.absoluteString)"
        if loadedFloorPlanKey == cacheKey, floorPlanImage != nil {
            return
        }
        loadedFloorPlanKey = cacheKey
        floorPlanImage = nil
        Task {
            do {
                let (data, _) = try await URLSession.shared.data(from: url)
                guard let image = UIImage(data: data) else { return }
                await MainActor.run {
                    floorPlanImage = image
                }
            } catch {
                await MainActor.run {
                    floorPlanImage = nil
                }
            }
        }
    }

    private func markGlideNeedsFrames() {
        guard glidePeople else {
            glideAnimating = false
            settleTask?.cancel()
            return
        }
        glideAnimating = true
        settleTask?.cancel()
        settleTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(PlayerGlide.maxDuration + 0.05))
            guard !Task.isCancelled else { return }
            if glide.isSettled(at: Date()) {
                glideAnimating = false
            }
        }
    }

    private func mapContent(now: Date) -> some View {
        MapReader { proxy in
            Map(position: $position) {
                if let circle = boundaryCircle {
                    let shown = zoneShrink?.visual(at: now)
                    let center = CLLocationCoordinate2D(latitude: circle.center.latitude, longitude: circle.center.longitude)
                    MapCircle(center: center, radius: shown?.radiusM ?? circle.radiusMeters)
                        .foregroundStyle(HuntColor.signal.opacity(0.18))
                        .stroke(HuntColor.signal, lineWidth: 2)
                    if let shown, let next = shown.nextRadiusM, shown.previewOpacity > 0 {
                        MapCircle(center: center, radius: next)
                            .foregroundStyle(.clear)
                            .stroke(HuntColor.paper.opacity(0.9 * shown.previewOpacity),
                                    style: StrokeStyle(lineWidth: 2.5, dash: [8, 6]))
                    }
                } else if boundary.count >= 3 {
                    MapPolygon(coordinates: boundary.map(\.coordinate))
                        .foregroundStyle(HuntColor.signal.opacity(0.18))
                        .stroke(HuntColor.signal, lineWidth: 2)
                } else if pendingVertices.count >= 2 {
                    MapPolyline(coordinates: pendingVertices.map(\.coordinate))
                        .stroke(HuntColor.signal, lineWidth: 2)
                }
                if let edge = highlightedEdge {
                    MapPolyline(coordinates: [edge.0.coordinate, edge.1.coordinate])
                        .stroke(HuntColor.paper, lineWidth: 4)
                }
                if footprintTrail.count >= 2 {
                    MapPolyline(coordinates: footprintTrail.map(\.coordinate))
                        .stroke(HuntColor.seeker.opacity(0.9), lineWidth: 3)
                }
                ForEach(Array(pendingVertices.enumerated()), id: \.offset) { _, point in
                    Annotation("Pending", coordinate: point.coordinate) {
                        Circle()
                            .fill(HuntColor.paper)
                            .frame(width: 10, height: 10)
                            .overlay(Circle().stroke(HuntColor.ink, lineWidth: 2))
                    }
                }
                if let center = pendingCircleCenter {
                    if let radius = pendingCircleRadiusMeters, radius > 1 {
                        MapCircle(center: center.coordinate, radius: radius)
                            .foregroundStyle(HuntColor.signal.opacity(0.1))
                            .stroke(HuntColor.paper, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                    }
                    Annotation("Center", coordinate: center.coordinate) {
                        Circle()
                            .stroke(HuntColor.safe, lineWidth: 3)
                            .frame(width: 14, height: 14)
                    }
                }
                // Out zones paint last so a hole in a spawn or safe zone still reads as out.
                ForEach(zones.filter { $0.kind != .outOfBounds }) { zone in
                    zoneContent(zone)
                }
                ForEach(zones.filter { $0.kind == .outOfBounds }) { zone in
                    zoneContent(zone)
                }
                if let scopeAim {
                    MapCircle(center: scopeAim.center.coordinate, radius: scopeAim.radiusM)
                        .foregroundStyle(HuntColor.seeker.opacity(0.12))
                        .stroke(HuntColor.seeker.opacity(0.55), lineWidth: 2)
                    if let wedge = scopeAim.wedgeCoordinates() {
                        MapPolygon(coordinates: wedge)
                            .foregroundStyle(HuntColor.seeker.opacity(0.2))
                            .stroke(HuntColor.seeker.opacity(0.7), lineWidth: 2)
                    }
                }
                ForEach(visibleReveals) { reveal in
                    revealContent(reveal)
                }
                ForEach(activeFloor?.landmarks ?? []) { landmark in
                    Annotation("", coordinate: CLLocationCoordinate2D(latitude: landmark.lat, longitude: landmark.lon)) {
                        LandmarkPin(name: landmark.name)
                    }
                }
                if emphasizeSpawn {
                    ForEach(zones.filter { $0.kind == .spawn }) { zone in
                        if let anchor = zone.points.first {
                            Annotation("", coordinate: anchor.coordinate) {
                                Image(systemName: "lock.fill")
                                    .font(.caption.weight(.bold))
                                    .padding(6)
                                    .background(HuntColor.ink, in: Circle())
                                    .foregroundStyle(HuntColor.paper)
                                    .accessibilityLabel("Locked spawn")
                            }
                        }
                    }
                }
                ForEach(visiblePeople) { person in
                    if shouldShow(person) {
                        // Empty title: PlayerPin owns the visual; MapKit titles would double the name.
                        Annotation("", coordinate: displayPoint(for: person, now: now).coordinate, anchor: .bottom) {
                            PlayerPin(
                                person: person,
                                fuzzy: fuzzyHiders && person.role == .hider && !person.isYou,
                                pingIntervalS: pingIntervalS,
                                now: now
                            )
                            .accessibilityLabel(person.name)
                        }
                    }
                }
            }
            .mapStyle(
                activeFloor?.overlay == nil
                    ? .hybrid(elevation: .flat, pointsOfInterest: .excludingAll)
                    : .standard(elevation: .flat, pointsOfInterest: .excludingAll)
            )
            .overlay {
                floorPlanOverlay(proxy: proxy)
            }
            .onMapCameraChange(
                frequency: (onCrosshair != nil || activeFloor?.overlay != nil) ? .continuous : .onEnd
            ) { context in
                let center = context.region.center
                crosshair = VisualPoint(latitude: center.latitude, longitude: center.longitude)
                onCrosshair?(crosshair)
            }
            .overlay(alignment: .center) {
                if onDrop != nil {
                    Image(systemName: "plus")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(HuntColor.paper)
                        .shadow(color: .black.opacity(0.8), radius: 4)
                        .allowsHitTesting(false)
                }
            }
            .overlay(alignment: .bottom) {
                if let onDrop {
                    VStack(spacing: 8) {
                        if let homeCoordinate {
                            Button {
                                let user = GeoPoint(
                                    latitude: homeCoordinate.latitude,
                                    longitude: homeCoordinate.longitude
                                )
                                frame(to: EditorCamera.region(user: user, boundary: [], isNew: true))
                            } label: {
                                Image(systemName: "location.fill")
                                    .font(.subheadline.weight(.semibold))
                                    .padding(12)
                                    .background(HuntColor.inkRaised, in: Circle())
                                    .foregroundStyle(HuntColor.signal)
                            }
                            .buttonStyle(.huntPress(.light))
                            .accessibilityLabel("My location")
                        }
                        Button {
                            onDrop(crosshair)
                        } label: {
                            Text("Drop point")
                                .font(.subheadline.weight(.semibold))
                                .padding(.horizontal, 16)
                                .padding(.vertical, 10)
                                .background(HuntColor.paper, in: Capsule())
                                .foregroundStyle(HuntColor.ink)
                        }
                        .buttonStyle(.huntPress(.medium))
                    }
                    .padding(.bottom, Self.attributionClearance)
                }
            }
            .overlay(alignment: .top) {
                if !floors.isEmpty {
                    floorSwitcher
                        .padding(.top, 8)
                }
            }
        }
        .onAppear { frame(to: region) }
        .onChange(of: frameID) { _, _ in
            frame(to: region)
        }
    }

    private var floorSwitcher: some View {
        Picker("Floor", selection: Binding(
            get: { floorSelection.wrappedValue ?? defaultFloorId ?? floors.first?.id ?? "" },
            set: { floorSelection.wrappedValue = $0 }
        )) {
            ForEach(floors) { floor in
                Text(floor.name).tag(floor.id)
            }
        }
        .pickerStyle(.segmented)
        .padding(.horizontal, 12)
        .accessibilityLabel("Floor")
    }

    @ViewBuilder
    private func floorPlanOverlay(proxy: MapProxy) -> some View {
        if let overlay = activeFloor?.overlay,
           let image = floorPlanImage
        {
            let northWest = CLLocationCoordinate2D(
                latitude: overlay.northWest.latitude,
                longitude: overlay.northWest.longitude
            )
            let southEast = CLLocationCoordinate2D(
                latitude: overlay.southEast.latitude,
                longitude: overlay.southEast.longitude
            )
            if let nwPoint = proxy.convert(northWest, to: .local),
               let sePoint = proxy.convert(southEast, to: .local)
            {
                let width = abs(sePoint.x - nwPoint.x)
                let height = abs(sePoint.y - nwPoint.y)
                let midX = (nwPoint.x + sePoint.x) / 2
                let midY = (nwPoint.y + sePoint.y) / 2
                Image(uiImage: image)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: width, height: height)
                    .rotationEffect(.degrees(overlay.bearingDeg))
                    .position(x: midX, y: midY)
                    // Under zone MapKit layers; keep translucent so spawn/safe/OOB stay readable.
                    .opacity(0.5)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
    }

    /// One camera update. Callers pass EditorCamera.region so the span stays the editor default.
    private func frame(to region: MKCoordinateRegion) {
        position = .region(region)
        crosshair = VisualPoint(latitude: region.center.latitude, longitude: region.center.longitude)
        onCrosshair?(crosshair)
    }

    private func shouldShow(_ person: VisualPlayer) -> Bool {
        // Server-sent pins (walkie, blown cover, OOB, …) must draw even when role is hidden.
        if person.fixAt != nil, !person.isYou { return true }
        if person.role == .hider { return showHiders || person.isYou }
        if person.role == .seeker { return showSeekers || person.isYou }
        return person.isYou
    }

    /// Prefer reveal pins for others; keep the local `isYou` pin once when both lists have them.
    private var revealPlayerIDs: Set<String> {
        Set(reveals.map(\.playerID))
    }

    private var youPlayerID: String? {
        people.first(where: \.isYou)?.id
    }

    private var visiblePeople: [VisualPlayer] {
        people.filter { person in
            person.isYou || !revealPlayerIDs.contains(person.id)
        }
    }

    private var visibleReveals: [MapReveal] {
        guard let youPlayerID else { return reveals }
        return reveals.filter { $0.playerID != youPlayerID }
    }

    /// Fuzzy pins are offset so the picture reads as "approximate", not exact.
    private func displayPoint(for person: VisualPlayer, now: Date) -> VisualPoint {
        let base = glidePeople ? (glide.point(for: person.id, at: now) ?? person.point) : person.point
        guard fuzzyHiders, person.role == .hider, !person.isYou else { return base }
        return VisualPoint(
            latitude: base.latitude + 0.00035,
            longitude: base.longitude - 0.00028
        )
    }

    @MapContentBuilder
    private func zoneContent(_ zone: VisualZone) -> some MapContent {
        let tint = tint(for: zone.kind)
        let width: CGFloat = (emphasizeSpawn && zone.kind == .spawn) ? 4 : 2
        let fillBase: Double = emphasizeSpawn && zone.kind == .spawn ? 0.45 : 0.28
        let fillOpacity = zone.kind == .safe ? fillBase * (1 - 0.78 * safeDim) : fillBase
        let strokeOpacity = zone.kind == .safe ? max(0.25, 1 - 0.65 * safeDim) : 1
        if zone.kind == .safe, let center = zone.points.first, let radius = zone.radiusMeters {
            MapCircle(center: center.coordinate, radius: radius)
                .foregroundStyle(tint.opacity(fillOpacity))
                .stroke(tint.opacity(strokeOpacity), lineWidth: width)
        } else if zone.points.count >= 3 {
            MapPolygon(coordinates: zone.points.map(\.coordinate))
                .foregroundStyle(tint.opacity(fillOpacity))
                .stroke(tint.opacity(strokeOpacity), lineWidth: width)
        } else if zone.points.count >= 2 {
            MapPolyline(coordinates: zone.points.map(\.coordinate))
                .stroke(tint.opacity(strokeOpacity), lineWidth: width)
        }
        if !zone.name.isEmpty,
           zone.kind == .safe || zone.kind == .outOfBounds || zone.kind == .spawn,
           let anchor = zone.points.first {
            // Empty title: Text below is the only label; MapKit titles would double it.
            Annotation("", coordinate: anchor.coordinate) {
                Text(zone.name)
                    .font(.caption2.weight(.bold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(.black.opacity(0.72), in: Capsule())
                    .foregroundStyle(HuntColor.paper.opacity(zone.kind == .safe ? strokeOpacity : 1))
                    .accessibilityLabel(zone.name)
            }
        }
    }

    @MapContentBuilder
    private func revealContent(_ reveal: MapReveal) -> some MapContent {
        let color = RevealPalette.color(at: reveal.colorIndex)
        // Precise pins use radius 0. Any positive radius is a fuzzy circle.
        if reveal.radiusMeters > 0 {
            MapCircle(center: reveal.center.coordinate, radius: reveal.radiusMeters)
                .foregroundStyle(color.opacity(0.22))
                .stroke(color, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
        }
        // Empty title: RevealPin owns the visual; MapKit titles would double the name.
        Annotation("", coordinate: reveal.center.coordinate, anchor: .bottom) {
            RevealPin(
                name: reveal.name,
                playerID: reveal.playerID,
                color: color,
                fuzzy: reveal.radiusMeters > 0
            )
            .accessibilityLabel(reveal.name)
        }
    }

    private func tint(for kind: VisualZone.Kind) -> Color {
        switch kind {
        case .safe: HuntColor.safe
        case .outOfBounds: HuntColor.warning
        case .spawn: HuntColor.seeker
        }
    }
}

/// Smaller than `PlayerPin` and non-interactive so taps reach player markers.
struct LandmarkPin: View {
    var name: String

    var body: some View {
        Circle()
            .fill(HuntColor.muted.opacity(0.9))
            .frame(width: 6, height: 6)
            .overlay(Circle().stroke(HuntColor.paper.opacity(0.85), lineWidth: 1))
            .accessibilityLabel(name)
            .allowsHitTesting(false)
    }
}

struct RevealPin: View {
    var name: String
    var playerID: String
    var color: Color
    var fuzzy: Bool

    var body: some View {
        // Avatar sits above the ground dot; annotation anchor is .bottom so
        // zoom keeps a steady on-screen size (MapKit annotation points).
        VStack(spacing: 2) {
            if !fuzzy {
                PlayerAvatar(name: name, playerID: playerID, size: 22)
            }
            Circle()
                .fill(color)
                .frame(width: fuzzy ? 12 : 10, height: fuzzy ? 12 : 10)
                .overlay {
                    if !fuzzy {
                        Circle().stroke(HuntColor.paper, lineWidth: 1.5)
                    }
                }
        }
    }
}

struct PlayerPin: View {
    var person: VisualPlayer
    var fuzzy: Bool
    var pingIntervalS: Int
    var now: Date

    var body: some View {
        let dim = PinStaleness.pinOpacity(
            fixAt: person.fixAt,
            fixKind: person.fixKind,
            status: person.status,
            pingIntervalS: pingIntervalS,
            now: now
        )
        VStack(spacing: 2) {
            if !fuzzy {
                PlayerAvatar(name: person.name, playerID: person.id, size: 24)
            }
            ZStack {
                Circle()
                    .fill(person.role.tint)
                    .frame(width: fuzzy ? 36 : 12, height: fuzzy ? 36 : 12)
                    .opacity(fuzzy ? 0.35 : 1)
                if !fuzzy {
                    Circle()
                        .stroke(HuntColor.paper, lineWidth: 2)
                        .frame(width: 12, height: 12)
                }
            }
        }
        .opacity(dim)
    }
}
