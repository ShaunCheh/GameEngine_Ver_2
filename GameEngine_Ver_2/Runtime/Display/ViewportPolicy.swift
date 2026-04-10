import CoreGraphics
import Foundation

enum ViewportPolicy: Equatable {
    case singleFullSurface
}

struct ViewportID: RawRepresentable, Equatable, Hashable {
    var rawValue: String

    static let main = ViewportID(rawValue: "main")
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
