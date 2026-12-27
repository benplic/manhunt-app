import Foundation

/// Home + submode blurbs for the App Store–shipped short-term modes.
enum HomeCopy {
    static let chooseGameTitle = "Choose a game"
    static let chooseGameBlurb = "One-session games in a park or plaza you draw."

    static let shortTermTitle = "Short-term games"
    static let shortTermBlurb = "One-session games in a park or plaza you draw."

    static let classicTitle = "Classic manhunt"
    static let classicBlurb = "Run, hide, and hunt inside a drawn arena."

    static let incognitoTitle = "Incognito"
    static let incognitoBlurb = "Blend in and pulse-tag up close — best for crowded areas."
}

/// Home drill-down before create.
enum HomeRoute: Equatable {
    case families
    case shortTermSubmodes
}

/// Playable short-term submodes in the App Store build.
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