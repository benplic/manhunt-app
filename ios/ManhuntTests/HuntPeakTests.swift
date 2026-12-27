import XCTest
@testable import Manhunt

final class HuntPeakTests: XCTestCase {
    func testMissingAudioResourceReturnsNil() {
        XCTAssertNil(HuntPeakAudio.resourceURL(named: "definitely_missing_peak_cue_zz"))
    }

    func testPeakAnnouncementEquatableUsesAllFields() {
        let id = UUID()
        let first = PeakAnnouncement(
            id: id,
            kind: .start,
            title: "HUNT STARTED",
            subtitle: nil,
            accent: .signal
        )
        let same = PeakAnnouncement(
            id: id,
            kind: .start,
            title: "HUNT STARTED",
            subtitle: nil,
            accent: .signal
        )
        let differentId = PeakAnnouncement(
            id: UUID(),
            kind: .start,
            title: "HUNT STARTED",
            subtitle: nil,
            accent: .signal
        )
        XCTAssertEqual(first, same)
        XCTAssertNotEqual(first, differentId)
    }
}