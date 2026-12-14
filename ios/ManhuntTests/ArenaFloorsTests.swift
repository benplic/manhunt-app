import XCTest
@testable import Manhunt

final class ArenaFloorsTests: XCTestCase {
    func testArenaDecodesMerc42FloorsLandmarksAndOverlay() throws {
        let json = """
        {
          "id": "00000000-0000-0000-0000-00000000e001",
          "name": "Queens Center (sample)",
          "boundary_circle": {
            "center": {"lat": 40.7348, "lon": -73.8688},
            "radius_m": 220
          },
          "boundary": [],
          "zones": [],
          "default_floor_id": "L1",
          "floors": [
            {
              "id": "L1",
              "name": "Level 1",
              "overlay": {
                "asset": "hide42_l1",
                "north_west": {"lat": 40.7356, "lon": -73.8700},
                "south_east": {"lat": 40.7340, "lon": -73.8676},
                "bearing_deg": 0
              },
              "landmarks": [
                {"id": "food_court", "name": "Food Court", "lat": 40.735, "lon": -73.869, "kind": "landmark"},
                {"id": "apple", "name": "Apple Store", "lat": 40.7346, "lon": -73.8685, "kind": "store"}
              ]
            }
          ]
        }
        """
        let arena = try JSONDecoder().decode(Arena.self, from: Data(json.utf8))
        XCTAssertEqual(arena.defaultFloorId, "L1")
        XCTAssertEqual(arena.floors.count, 1)
        XCTAssertEqual(arena.floors[0].overlay?.asset, "hide42_l1")
        XCTAssertGreaterThanOrEqual(arena.floors[0].landmarks.count, 2)
        XCTAssertEqual(arena.resolvedFloor(selectedId: nil)?.id, "L1")

        let base = URL(string: "http://127.0.0.1:8000")!
        XCTAssertEqual(
            FloorOverlayAssets.imageURL(asset: "hide42_l1", apiBase: base)?.path,
            "/static/demo/hide42_l1.png"
        )
    }
}