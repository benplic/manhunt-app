import SwiftUI

extension View {
    /// Solid raised sheet (no glass). Keep `.presentationDetents` on the `.sheet` caller.
    func huntSolidSheet() -> some View {
        presentationBackground(HuntColor.inkRaised)
            .background(HuntColor.inkRaised)
    }
}