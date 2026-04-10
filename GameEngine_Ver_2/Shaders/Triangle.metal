#include <metal_stdlib>

using namespace metal;

struct TriangleVertex {
    float2 position;
};

struct TriangleUniforms {
    float3x3 clipFromModel;
    float4 color;
};

struct TriangleRasterizerData {
    float4 position [[position]];
    float4 color;
};

vertex TriangleRasterizerData triangleVertexMain(
    constant TriangleVertex *vertices [[buffer(0)]],
    constant TriangleUniforms& uniforms [[buffer(1)]],
    uint vertexID [[vertex_id]]
) {
    TriangleRasterizerData out;
    float3 clipPosition = uniforms.clipFromModel * float3(vertices[vertexID].position, 1.0);
    out.position = float4(clipPosition.xy, 0.0, 1.0);
    out.color = uniforms.color;
    return out;
}

fragment float4 triangleFragmentMain(TriangleRasterizerData in [[stage_in]]) {
    return in.color;
}
