import Foundation

/// Version and build number shown (small, muted) at the bottom of Home so testers can tell
/// which sideload they are on. Not shown on the sign-in screen.
enum BuildInfo {
    /// Label for the running app, read from Info.plist (`MARKETING_VERSION` / `CURRENT_PROJECT_VERSION`).
    static var current: String {
        let info = Bundle.main.infoDictionary
        return label(
            version: info?["CFBundleShortVersionString"] as? String,
            build: info?["CFBundleVersion"] as? String
        )
    }

    static func label(version: String?, build: String?) -> String {
        let version = clean(version)
        let build = clean(build)
        switch (version, build) {
        case let (version?, build?): return "v\(version) (\(build))"
        case let (nil, build?): return "build \(build)"
        case let (version?, nil): return "v\(version)"
        case (nil, nil): return "build unknown"
        }
    }

    private static func clean(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }
}
