import Foundation

enum LobbyCopy {
    /// Soft social norm for Incognito lobbies (design spec: arrive separately).
    static let incognitoArriveTip =
        "Join from home when you can. Spread out, and don’t coordinate outfits before you start."

    static let proximityWarning =
        "You may be too close to someone in this lobby. Spread out before the hunt starts."

    /// Empty-lobby-only Blind Lobby prompt (spec copy).
    static let blindLobbyPrompt =
        "Want a more anonymous experience? Turn on Blind Lobby now before anyone joins."

    static let blindLobbyOnGuest =
        "Blind Lobby is on. Names stay hidden until a tag involves you."

    /// Hosting subtitle when Blind Lobby hides the host’s display name from guests.
    static let blindLobbyHostHosting = "Host is hosting"

    static let redactedPlayer = "Hidden player"
}