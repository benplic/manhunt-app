import XCTest
@testable import Manhunt

/// Home-screen build indicator text (no simulator UI).
final class BuildInfoTests: XCTestCase {
    func testLabelShowsVersionAndBuildNumber() {
        XCTAssertEqual(BuildInfo.label(version: "0.1.0", build: "7"), "v0.1.0 (7)")
    }

    func testLabelFallsBackToBuildOnlyWhenVersionMissing() {
        XCTAssertEqual(BuildInfo.label(version: nil, build: "7"), "build 7")
    }

    func testLabelFallsBackToVersionOnlyWhenBuildMissing() {
        XCTAssertEqual(BuildInfo.label(version: "0.1.0", build: nil), "v0.1.0")
    }

    func testLabelIgnoresBlankValues() {
        XCTAssertEqual(BuildInfo.label(version: " ", build: ""), "build unknown")
    }

    func testCurrentLabelReadsTheBundle() {
        let info = Bundle(for: AppStore.self).infoDictionary
        let build = info?["CFBundleVersion"] as? String
        XCTAssertNotNil(build)
        XCTAssertTrue(BuildInfo.current.contains(build ?? "?"))
    }
}
