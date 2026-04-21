#include <metal_stdlib>

using namespace metal;

struct VirtualControlsCircleUniforms {
    float2 centerClip;
    float2 radiusClip;
    float4 fillColor;
    float4 strokeColor;
    float strokeInnerRadius;
    float3 padding;
};

struct VirtualControlsGlyphUniforms {
    float2 centerClip;
    float2 halfSizeClip;
    float4 color;
    uint glyphKind;
    float strokeHalfWidth;
    float2 padding;
};

struct VirtualControlsRoundedRectUniforms {
    float2 centerClip;
    float2 halfSizeClip;
    float2 halfSizePoints;
    float4 fillColor;
    float4 strokeColor;
    float cornerRadiusPoints;
    float strokeWidthPoints;
    float2 padding;
};

struct VirtualControlsRasterizerData {
    float4 position [[position]];
    float2 localPosition;
};

vertex VirtualControlsRasterizerData virtualControlsCircleVertexMain(
    constant float2 *localPositions [[buffer(0)]],
    constant VirtualControlsCircleUniforms& uniforms [[buffer(1)]],
    uint vertexID [[vertex_id]]
) {
    VirtualControlsRasterizerData out;
    float2 localPosition = localPositions[vertexID];
    out.position = float4(uniforms.centerClip + localPosition * uniforms.radiusClip, 0.0, 1.0);
    out.localPosition = localPosition;
    return out;
}

vertex VirtualControlsRasterizerData virtualControlsRoundedRectVertexMain(
    constant float2 *localPositions [[buffer(0)]],
    constant VirtualControlsRoundedRectUniforms& uniforms [[buffer(1)]],
    uint vertexID [[vertex_id]]
) {
    VirtualControlsRasterizerData out;
    float2 localPosition = localPositions[vertexID];
    out.position = float4(uniforms.centerClip + localPosition * uniforms.halfSizeClip, 0.0, 1.0);
    out.localPosition = localPosition * uniforms.halfSizePoints;
    return out;
}

fragment float4 virtualControlsCircleFragmentMain(
    VirtualControlsRasterizerData in [[stage_in]],
    constant VirtualControlsCircleUniforms& uniforms [[buffer(0)]]
) {
    float distanceFromCenter = length(in.localPosition);
    float edge = max(fwidth(distanceFromCenter), 1e-4);
    float coverage = 1.0 - smoothstep(1.0 - edge, 1.0 + edge, distanceFromCenter);
    if (coverage <= 0.0) {
        discard_fragment();
    }

    float strokeMix = smoothstep(
        uniforms.strokeInnerRadius - edge,
        uniforms.strokeInnerRadius + edge,
        distanceFromCenter
    );
    float4 color = mix(uniforms.fillColor, uniforms.strokeColor, strokeMix);
    color.a *= coverage;
    return color;
}

static float roundedRectDistance(float2 point, float2 halfSize, float cornerRadius) {
    float clampedCornerRadius = min(cornerRadius, min(halfSize.x, halfSize.y));
    float2 innerHalfSize = max(halfSize - float2(clampedCornerRadius, clampedCornerRadius), float2(0.0));
    float2 delta = abs(point) - innerHalfSize;
    return length(max(delta, float2(0.0))) + min(max(delta.x, delta.y), 0.0) - clampedCornerRadius;
}

fragment float4 virtualControlsRoundedRectFragmentMain(
    VirtualControlsRasterizerData in [[stage_in]],
    constant VirtualControlsRoundedRectUniforms& uniforms [[buffer(0)]]
) {
    float distanceToEdge = roundedRectDistance(
        in.localPosition,
        uniforms.halfSizePoints,
        uniforms.cornerRadiusPoints
    );
    float edge = max(fwidth(distanceToEdge), 1e-4);
    float coverage = 1.0 - smoothstep(-edge, edge, distanceToEdge);
    if (coverage <= 0.0) {
        discard_fragment();
    }

    float4 color = uniforms.fillColor;
    if (uniforms.strokeWidthPoints > 0.0) {
        float2 innerHalfSize = max(
            uniforms.halfSizePoints - float2(uniforms.strokeWidthPoints, uniforms.strokeWidthPoints),
            float2(0.0)
        );
        float innerCornerRadius = max(uniforms.cornerRadiusPoints - uniforms.strokeWidthPoints, 0.0);
        float distanceToInnerEdge = roundedRectDistance(
            in.localPosition,
            innerHalfSize,
            innerCornerRadius
        );
        float strokeMix = smoothstep(-edge, edge, distanceToInnerEdge);
        color = mix(uniforms.fillColor, uniforms.strokeColor, strokeMix);
    }
    color.a *= coverage;
    return color;
}

vertex VirtualControlsRasterizerData virtualControlsGlyphVertexMain(
    constant float2 *localPositions [[buffer(0)]],
    constant VirtualControlsGlyphUniforms& uniforms [[buffer(1)]],
    uint vertexID [[vertex_id]]
) {
    VirtualControlsRasterizerData out;
    float2 localPosition = localPositions[vertexID];
    out.position = float4(uniforms.centerClip + localPosition * uniforms.halfSizeClip, 0.0, 1.0);
    out.localPosition = localPosition;
    return out;
}

static float distanceToLineSegment(float2 point, float2 startPoint, float2 endPoint) {
    float2 segment = endPoint - startPoint;
    float segmentLengthSquared = max(dot(segment, segment), 1e-5);
    float projection = clamp(dot(point - startPoint, segment) / segmentLengthSquared, 0.0, 1.0);
    float2 closestPoint = startPoint + segment * projection;
    return length(point - closestPoint);
}

static float glyphADistance(float2 point) {
    float leftLeg = distanceToLineSegment(point, float2(-0.68, -0.82), float2(0.0, 0.86));
    float rightLeg = distanceToLineSegment(point, float2(0.0, 0.86), float2(0.68, -0.82));
    float crossBar = distanceToLineSegment(point, float2(-0.32, -0.02), float2(0.32, -0.02));
    return min(leftLeg, min(rightLeg, crossBar));
}

static float glyphBDistance(float2 point) {
    float spine = distanceToLineSegment(point, float2(-0.56, -0.82), float2(-0.56, 0.82));
    float topBar = distanceToLineSegment(point, float2(-0.56, 0.82), float2(0.36, 0.82));
    float middleBar = distanceToLineSegment(point, float2(-0.24, 0.0), float2(0.34, 0.0));
    float bottomBar = distanceToLineSegment(point, float2(-0.56, -0.82), float2(0.36, -0.82));
    float upperRight = distanceToLineSegment(point, float2(0.36, 0.82), float2(0.36, 0.06));
    float lowerRight = distanceToLineSegment(point, float2(0.36, -0.82), float2(0.36, -0.06));

    return min(
        min(spine, topBar),
        min(middleBar, min(bottomBar, min(upperRight, lowerRight)))
    );
}

static float glyphDistance(float2 point, uint glyphKind) {
    switch (glyphKind) {
        case 0:
            return glyphADistance(point);
        case 1:
            return glyphBDistance(point);
        default:
            return 10.0;
    }
}

fragment float4 virtualControlsGlyphFragmentMain(
    VirtualControlsRasterizerData in [[stage_in]],
    constant VirtualControlsGlyphUniforms& uniforms [[buffer(0)]]
) {
    float distanceToGlyph = glyphDistance(in.localPosition, uniforms.glyphKind);
    float edge = max(fwidth(distanceToGlyph), 1e-4);
    float coverage = 1.0 - smoothstep(
        uniforms.strokeHalfWidth - edge,
        uniforms.strokeHalfWidth + edge,
        distanceToGlyph
    );
    if (coverage <= 0.0) {
        discard_fragment();
    }

    float4 color = uniforms.color;
    color.a *= coverage;
    return color;
}
