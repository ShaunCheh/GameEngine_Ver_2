import CoreGraphics
import Foundation

struct SplitVerticalViewportConfiguration: Equatable {
    var gameplayHeightRatio: CGFloat = 0.5
    var minimumControlsHeight: CGFloat = 220
    var minimumGameplayHeight: CGFloat = 160
}

enum ViewportPolicy: Equatable {
    case singleFullSurface
    case splitVertical(SplitVerticalViewportConfiguration)
}

struct ViewportID: RawRepresentable, Equatable, Hashable {
    var rawValue: String

    static let main = ViewportID(rawValue: "main")
    static let gameplay = ViewportID(rawValue: "gameplay")
    static let virtualControls = ViewportID(rawValue: "virtualControls")
}

struct ViewportDescriptor: Equatable {
    var id: ViewportID
    var rectPxTopLeft: CGRect
}

struct ViewportLayout: Equatable {
    // All viewport rectangles use top-left pixel coordinates so UI, input,
    // and renderer code can share the same geometry convention.
    var presentationPixelSize: CGSize
    var viewports: [ViewportDescriptor]
}

extension ViewportLayout {
    func viewport(for id: ViewportID) -> ViewportDescriptor? {
        viewports.first(where: { $0.id == id })
    }

    var mainViewport: ViewportDescriptor? {
        viewport(for: .main) ?? viewports.first
    }
}
