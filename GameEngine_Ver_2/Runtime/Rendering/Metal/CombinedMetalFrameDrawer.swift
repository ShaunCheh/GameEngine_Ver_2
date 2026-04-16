// Stage 0 fixes the final host-facing type name without splitting the
// existing combined implementation yet. Later stages replace this alias with
// a real combined drawer that orchestrates multiple Metal renderers.
typealias CombinedMetalFrameDrawer = MetalRenderer
