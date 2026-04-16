import Foundation

@MainActor
final class SceneMetalRenderer {
    // Stage 0 reserves the final scene renderer ownership point so later
    // stages can move scene frame caching and TrianglePipeline encoding here
    // without renaming files or platform assembly again. Stage 1 keeps the new
    // MetalComposableRenderer contract separate so this type can adopt it in
    // the real split without changing its final file boundary.
}
