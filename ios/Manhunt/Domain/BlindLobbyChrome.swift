import Foundation

/// Presentation rules for Incognito Blind Lobby name redaction (server may still send names).
enum BlindLobbyChrome {
    static func shouldRedactName(blindLobby: Bool, isSelf: Bool, revealName: Bool) -> Bool {
        blindLobby && !isSelf && !revealName
    }
}