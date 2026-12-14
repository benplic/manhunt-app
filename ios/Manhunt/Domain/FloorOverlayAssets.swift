import Foundation

/// Resolves server overlay asset ids to fetchable URLs for the demo mall plan.
enum FloorOverlayAssets {
    static func imageURL(asset: String, apiBase: URL) -> URL? {
        switch asset {
        case "hide42_l1":
            return URL(string: "/static/demo/hide42_l1.png", relativeTo: apiBase)
        default:
            return nil
        }
    }
}