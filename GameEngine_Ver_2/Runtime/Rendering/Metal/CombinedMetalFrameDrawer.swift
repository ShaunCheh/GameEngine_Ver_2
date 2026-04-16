// Stage 0 fixes the final host-facing type name without splitting the
// existing combined implementation yet. Stage 1 now fixes the composition
// contracts around that future split. Later stages replace this alias with a
// real combined drawer that orchestrates multiple MetalComposableRenderer
// instances.
typealias CombinedMetalFrameDrawer = MetalRenderer
