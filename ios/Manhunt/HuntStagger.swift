import SwiftUI

/// List/card entrance delays. Non-uniform steps (~0, 50, 90, 120… ms); capped at index 8.
enum HuntStagger {
    private static let delays: [Double] = [
        0, 0.05, 0.09, 0.12, 0.15, 0.18, 0.21, 0.24, 0.27,
    ]

    static func delay(for index: Int) -> Double {
        let capped = min(max(index, 0), 8)
        return delays[capped]
    }
}

private struct HuntStaggerModifier: ViewModifier {
    let index: Int
    let reduceMotion: Bool
    @State private var visible = false

    func body(content: Content) -> some View {
        content
            .opacity(visible ? 1 : 0)
            .offset(y: visible || reduceMotion ? 0 : 8)
            .allowsHitTesting(true)
            .task(id: index) {
                visible = false
                let delay = HuntStagger.delay(for: index)
                if delay > 0, !reduceMotion {
                    try? await Task.sleep(for: .seconds(delay))
                }
                if reduceMotion {
                    visible = true
                } else {
                    withAnimation(HuntMotion.ui) {
                        visible = true
                    }
                }
            }
    }
}

extension View {
    func huntStagger(index: Int, reduceMotion: Bool) -> some View {
        modifier(HuntStaggerModifier(index: index, reduceMotion: reduceMotion))
    }
}