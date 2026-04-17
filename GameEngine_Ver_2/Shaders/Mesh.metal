#include <metal_stdlib>

using namespace metal;

struct MeshVertex {
    float4 position;
    float4 normal;
};

struct MeshFrameUniforms {
    float4x4 clipFromModel;
    float3x3 worldNormalFromModel;
    float3 padding;
};

struct MeshMaterialUniforms {
    float4 baseColor;
};

struct MeshRasterizerData {
    float4 position [[position]];
    float3 normalWorld;
};

vertex MeshRasterizerData meshVertexMain(
    constant MeshVertex *vertices [[buffer(0)]],
    constant MeshFrameUniforms& frameUniforms [[buffer(1)]],
    uint vertexID [[vertex_id]]
) {
    MeshRasterizerData out;
    MeshVertex meshVertex = vertices[vertexID];
    out.position = frameUniforms.clipFromModel * float4(meshVertex.position.xyz, 1.0);
    out.normalWorld = normalize(frameUniforms.worldNormalFromModel * meshVertex.normal.xyz);
    return out;
}

fragment float4 meshFragmentMain(
    MeshRasterizerData in [[stage_in]],
    constant MeshMaterialUniforms& materialUniforms [[buffer(0)]]
) {
    float3 normalWorld = normalize(in.normalWorld);
    float3 lightDirectionWorld = normalize(float3(0.35, 1.0, 0.45));
    float diffuse = max(dot(normalWorld, lightDirectionWorld), 0.0);
    float lighting = 0.26 + diffuse * 0.74;
    return float4(materialUniforms.baseColor.rgb * lighting, materialUniforms.baseColor.a);
}
