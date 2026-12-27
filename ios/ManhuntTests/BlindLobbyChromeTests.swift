import XCTest
@testable import Manhunt

final class BlindLobbyChromeTests: XCTestCase {
    func testRedactsOthersWhenBlind() {
        XCTAssertTrue(BlindLobbyChrome.shouldRedactName(blindLobby: true, isSelf: false, revealName: false))
        XCTAssertFalse(BlindLobbyChrome.shouldRedactName(blindLobby: true, isSelf: true, revealName: false))
        XCTAssertFalse(BlindLobbyChrome.shouldRedactName(blindLobby: false, isSelf: false, revealName: false))
        XCTAssertFalse(BlindLobbyChrome.shouldRedactName(blindLobby: true, isSelf: false, revealName: true))
    }
}