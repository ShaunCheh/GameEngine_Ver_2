#include <metal_stdlib>

using namespace metal;

struct SteeringIndicatorArcUniforms {
    float2 centerClip;
    float2 halfSizeClip;
    float2 halfSizePoints;
    float2 padding0;
    float4 fillColor;
    float radiusPoints;
    float bandHalfThicknessPoints;
    float startAngleRadians;
    float endAngleRadians;
};

struct SteeringIndicatorTriangleVertex {
    float2 positionClip;
};

struct SteeringIndicatorTriangleColor {
    float4 fillColor;
};

struct SteeringIndicatorRasterizerData {
    float4 position [[position]];
    float2 localPosition;
};

vertex SteeringIndicatorRasterizerData steeringIndicatorArcVertexMain(
    constant float2 *localPositions [[buffer(0)]],
    constant SteeringIndicatorArcUniforms& uniforms [[buffer(1)]],
    uint vertexID [[vertex_id]]
) {
    SteeringIndicatorRasterizerData out;
    float2 localPosition = localPositions[vertexID];
    out.position = float4(
        uniforms.centerClip + localPosition * uniforms.halfSizeClip,
        0.0,
        1.0
    );
    out.localPosition = localPosition * uniforms.halfSizePoints;
    return out;
}

static float wrappedAngleDelta(float fromAngle, float toAngle) {
    float delta = fmod(toAngle - fromAngle + M_PI_F, 2.0 * M_PI_F);
    if (delta < 0.0) {
        delta += 2.0 * M_PI_F;
    }
    return delta - M_PI_F;
}

static bool angleInsideArc(float angle, float startAngle, float endAngle) {
    if (startAngle <= endAngle) {
        return angle >= startAngle && angle <= endAngle;
    }

    return angle >= startAngle || angle <= endAngle;
}

fragment float4 steeringIndicatorArcFragmentMain(
    SteeringIndicatorRasterizerData in [[stage_in]],
    constant SteeringIndicatorArcUniforms& uniforms [[buffer(0)]]
) {
    float radius = length(in.localPosition);
    float bandDistance = abs(radius - uniforms.radiusPoints) - uniforms.bandHalfThicknessPoints;
    // CPU layout resolves steering angles in UI space (Y-down); flip Y here so
    // the analytical arc uses the same convention as the triangle cursor.
    float angle = atan2(-in.localPosition.y, in.localPosition.x);

    float angularDistance = 0.0;
    if (!angleInsideArc(angle, uniforms.startAngleRadians, uniforms.endAngleRadians)) {
        angularDistance = min(
            abs(wrappedAngleDelta(angle, uniforms.startAngleRadians)),
            abs(wrappedAngleDelta(angle, uniforms.endAngleRadians))
        ) * max(uniforms.radiusPoints, 1.0);
    }

    float distanceToEdge = max(bandDistance, angularDistance);
    float edge = max(fwidth(distanceToEdge), 1e-4);
    float coverage = 1.0 - smoothstep(-edge, edge, distanceToEdge);
    if (coverage <= 0.0) {
        discard_fragment();
    }

    float4 color = uniforms.fillColor;
    color.a *= coverage;
    return color;
}

vertex float4 steeringIndicatorTriangleVertexMain(
    constant SteeringIndicatorTriangleVertex *vertices [[buffer(0)]],
    uint vertexID [[vertex_id]]
) {
    return float4(vertices[vertexID].positionClip, 0.0, 1.0);
}

fragment float4 steeringIndicatorTriangleFragmentMain(
    constant SteeringIndicatorTriangleColor& color [[buffer(0)]]
) {
    return color.fillColor;
}
