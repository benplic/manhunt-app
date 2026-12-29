import CoreLocation
import Foundation

/// Map wedge shown while Scope is active: extended pulse range along device heading.
struct ScopeAimOverlay: Equatable {
    var center: VisualPoint
    var headingDeg: Double?
    var radiusM: Double
    var halfAngleDeg: Double

    /// Cone outline for MapKit. Nil when heading is unknown (bubble-only UX).
    func wedgeCoordinates(steps: Int = 24) -> [CLLocationCoordinate2D]? {
        guard let headingDeg else { return nil }
        let lat0 = center.latitude
        let scale = cos(lat0 * .pi / 180)
        let start = (headingDeg - halfAngleDeg) * .pi / 180
        let end = (headingDeg + halfAngleDeg) * .pi / 180
        var points: [CLLocationCoordinate2D] = [center.coordinate]
        let count = max(steps, 3)
        for index in 0 ... count {
            let t = Double(index) / Double(count)
            let bearing = start + (end - start) * t
            let north = radiusM * cos(bearing)
            let east = radiusM * sin(bearing)
            let lat = lat0 + north / ArenaGeometry.metersPerDegree
            let lon = center.longitude + east / (ArenaGeometry.metersPerDegree * max(scale, 1e-9))
            points.append(CLLocationCoordinate2D(latitude: lat, longitude: lon))
        }
        points.append(center.coordinate)
        return points
    }
}