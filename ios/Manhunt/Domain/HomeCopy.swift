import Foundation

/// Verbatim home + submode blurbs from Incognito P1 global constraints.
enum HomeCopy {
    static let chooseGameTitle = "Choose a game"
    static let chooseGameBlurb = "Pick short-term or long-term, then a mode."

    static let shortTermTitle = "Short-term games"
    static let shortTermBlurb = "One-session games in a park or plaza you draw."

    static let longTermTitle = "Long-term games"
    static let longTermBlurb = "Days-or-weeks hunts for a class, club, or friend group."

    static let classicTitle = "Classic Manhunt"
    static let classicBlurb = "Run, hide, and hunt inside a drawn arena."

    static let incognitoTitle = "Incognito"
    static let incognitoBlurb = "Blend in and pulse-tag up close — best for crowded areas."

    static let ctfTitle = "Capture the Flag"
    static let ctfBlurb = "Grab the flag and bring it home."

    static let seniorAssassinTitle = "Senior Assassin"
    static let seniorAssassinBlurb = "Assigned targets across campus — weeks, not minutes."

    static let collegeGameTitle = "College game"
    static let collegeGameBlurb = "Season-long cohort play for a school or club."

    static let comingSoon = "Coming soon"
}

/// Home drill-down before create: family cards, then submodes (or long-term stubs).
enum HomeRoute: Equatable {
    case families
    case shortTermSubmodes
    case longTermSubmodes
}

/// Playable short-term submodes in P1.
enum HomeSubmode: String, Equatable {
    case classic
    case incognito

    var presetID: String { rawValue }

    var title: String {
        switch self {
        case .classic: HomeCopy.classicTitle
        case .incognito: HomeCopy.incognitoTitle
        }
    }

    var blurb: String {
        switch self {
        case .classic: HomeCopy.classicBlurb
        case .incognito: HomeCopy.incognitoBlurb
        }
    }
}