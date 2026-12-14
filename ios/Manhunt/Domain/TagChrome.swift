import Foundation

/// Live tagging chrome keyed on server `tag_method`. Classic stays QR-only.
enum TagChrome {
    static func usesPulseTagging(tagMethod: String?) -> Bool {
        tagMethod == "uwb_pulse"
    }

    static func showsQRScan(tagMethod: String?) -> Bool {
        !usesPulseTagging(tagMethod: tagMethod)
    }

    static func showsHiderTagCode(tagMethod: String?) -> Bool {
        showsQRScan(tagMethod: tagMethod)
    }

    static func seekerTagLabel(tagMethod: String?) -> String {
        usesPulseTagging(tagMethod: tagMethod) ? "Pulse" : "Scan tag"
    }

    /// Legacy name used by the scan button builder.
    static func scanLabel(tagMethod: String?) -> String {
        seekerTagLabel(tagMethod: tagMethod)
    }

    static func seekerTagHelp(tagMethod: String?) -> String {
        if usesPulseTagging(tagMethod: tagMethod) {
            return "Ultra-wideband pulse tags the nearest hider inside the bubble."
        }
        return "Scan the hider's rotating code. Both phones have to be within pairing range."
    }
}