import Foundation

@MainActor
final class SceneMetalRenderer {
    // Stage 0 reserves the final scene renderer ownership point so later
    // stages can move scene frame caching and TrianglePipeline encoding here
    // without renaming files or platform assembly again.
}
