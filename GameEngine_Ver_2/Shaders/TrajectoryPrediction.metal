#include <metal_stdlib>

using namespace metal;

struct TrajectoryPredictionVertex {
    float4 worldPositionAndAge;
    float edgeCoordinate;
    float3 padding;
};

struct TrajectoryPredictionUniforms {
    float4x4 clipFromWorld;
    float4 baseColor;
    float edgeSoftness;
    float ageFadeExponent;
    float2 padding;
};

struct TrajectoryPredictionRasterizerData {
    float4 position [[position]];
    float normalizedAge;
    float edgeCoordinate;
};

vertex TrajectoryPredictionRasterizerData trajectoryPredictionVertexMain(
    constant TrajectoryPredictionVertex *vertices [[buffer(0)]],
    constant TrajectoryPredictionUniforms& uniforms [[buffer(1)]],
    uint vertexID [[vertex_id]]
) {
    TrajectoryPredictionRasterizerData out;
    TrajectoryPredictionVertex trajectoryVertex = vertices[vertexID];
    out.position = uniforms.clipFromWorld * float4(trajectoryVertex.worldPositionAndAge.xyz, 1.0);
    out.normalizedAge = trajectoryVertex.worldPositionAndAge.w;
    out.edgeCoordinate = trajectoryVertex.edgeCoordinate;
    return out;
}

fragment float4 trajectoryPredictionFragmentMain(
    TrajectoryPredictionRasterizerData in [[stage_in]],
    constant TrajectoryPredictionUniforms& uniforms [[buffer(0)]]
) {
    float normalizedAge = clamp(in.normalizedAge, 0.0, 1.0);
    float ageFadeExponent = max(uniforms.ageFadeExponent, 0.001);
    float ageAlpha = pow(max(1.0 - normalizedAge, 0.0), ageFadeExponent);

    float edgeDistance = clamp(abs(in.edgeCoordinate), 0.0, 1.0);
    float edgeSoftStart = clamp(1.0 - uniforms.edgeSoftness, 0.0, 1.0);
    float edgeAlpha = 1.0 - smoothstep(edgeSoftStart, 1.0, edgeDistance);

    float alpha = uniforms.baseColor.a * ageAlpha * edgeAlpha;
    return float4(uniforms.baseColor.rgb, alpha);
}
