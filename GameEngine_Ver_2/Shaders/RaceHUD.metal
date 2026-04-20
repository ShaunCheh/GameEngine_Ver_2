#include <metal_stdlib>

using namespace metal;

struct RaceHUDRoundedRectUniforms {
    float2 centerClip;
    float2 halfSizeClip;
    float2 halfSizePoints;
    float4 fillColor;
    float cornerRadiusPoints;
    float3 padding;
};

struct RaceHUDGlyphUniforms {
    float2 centerClip;
    float2 halfSizeClip;
    float4 color;
    uint glyphKind;
    float strokeHalfWidth;
    float2 padding;
};

struct RaceHUDRasterizerData {
    float4 position [[position]];
    float2 localPosition;
};

vertex RaceHUDRasterizerData raceHUDRoundedRectVertexMain(
    constant float2 *localPositions [[buffer(0)]],
    constant RaceHUDRoundedRectUniforms& uniforms [[buffer(1)]],
    uint vertexID [[vertex_id]]
) {
    RaceHUDRasterizerData out;
    float2 localPosition = localPositions[vertexID];
    out.position = float4(uniforms.centerClip + localPosition * uniforms.halfSizeClip, 0.0, 1.0);
    out.localPosition = localPosition * uniforms.halfSizePoints;
    return out;
}

vertex RaceHUDRasterizerData raceHUDGlyphVertexMain(
    constant float2 *localPositions [[buffer(0)]],
    constant RaceHUDGlyphUniforms& uniforms [[buffer(1)]],
    uint vertexID [[vertex_id]]
) {
    RaceHUDRasterizerData out;
    float2 localPosition = localPositions[vertexID];
    out.position = float4(uniforms.centerClip + localPosition * uniforms.halfSizeClip, 0.0, 1.0);
    out.localPosition = localPosition;
    return out;
}

static float roundedRectDistance(float2 point, float2 halfSize, float cornerRadius) {
    float clampedCornerRadius = min(cornerRadius, min(halfSize.x, halfSize.y));
    float2 innerHalfSize = max(halfSize - float2(clampedCornerRadius, clampedCornerRadius), float2(0.0));
    float2 delta = abs(point) - innerHalfSize;
    return length(max(delta, float2(0.0))) + min(max(delta.x, delta.y), 0.0) - clampedCornerRadius;
}

fragment float4 raceHUDRoundedRectFragmentMain(
    RaceHUDRasterizerData in [[stage_in]],
    constant RaceHUDRoundedRectUniforms& uniforms [[buffer(0)]]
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
    color.a *= coverage;
    return color;
}

static float distanceToLineSegment(float2 point, float2 startPoint, float2 endPoint) {
    float2 segment = endPoint - startPoint;
    float segmentLengthSquared = max(dot(segment, segment), 1e-5);
    float projection = clamp(dot(point - startPoint, segment) / segmentLengthSquared, 0.0, 1.0);
    float2 closestPoint = startPoint + segment * projection;
    return length(point - closestPoint);
}

static float distanceToCircle(float2 point, float2 center, float radius) {
    return abs(length(point - center) - radius);
}

static float maskedSegmentDistance(float2 point, uint mask) {
    float minDistance = 10.0;

    if ((mask & (1u << 0u)) != 0u) {
        minDistance = min(minDistance, distanceToLineSegment(point, float2(-0.54, 0.84), float2(0.54, 0.84)));
    }
    if ((mask & (1u << 1u)) != 0u) {
        minDistance = min(minDistance, distanceToLineSegment(point, float2(-0.60, 0.76), float2(-0.60, 0.08)));
    }
    if ((mask & (1u << 2u)) != 0u) {
        minDistance = min(minDistance, distanceToLineSegment(point, float2(0.60, 0.76), float2(0.60, 0.08)));
    }
    if ((mask & (1u << 3u)) != 0u) {
        minDistance = min(minDistance, distanceToLineSegment(point, float2(-0.48, 0.00), float2(0.48, 0.00)));
    }
    if ((mask & (1u << 4u)) != 0u) {
        minDistance = min(minDistance, distanceToLineSegment(point, float2(-0.60, -0.08), float2(-0.60, -0.76)));
    }
    if ((mask & (1u << 5u)) != 0u) {
        minDistance = min(minDistance, distanceToLineSegment(point, float2(0.60, -0.08), float2(0.60, -0.76)));
    }
    if ((mask & (1u << 6u)) != 0u) {
        minDistance = min(minDistance, distanceToLineSegment(point, float2(-0.54, -0.84), float2(0.54, -0.84)));
    }
    if ((mask & (1u << 7u)) != 0u) {
        minDistance = min(minDistance, distanceToLineSegment(point, float2(-0.52, 0.72), float2(-0.04, 0.08)));
    }
    if ((mask & (1u << 8u)) != 0u) {
        minDistance = min(minDistance, distanceToLineSegment(point, float2(0.04, 0.08), float2(0.52, 0.72)));
    }
    if ((mask & (1u << 9u)) != 0u) {
        minDistance = min(minDistance, distanceToLineSegment(point, float2(-0.52, -0.72), float2(-0.04, -0.08)));
    }
    if ((mask & (1u << 10u)) != 0u) {
        minDistance = min(minDistance, distanceToLineSegment(point, float2(0.04, -0.08), float2(0.52, -0.72)));
    }
    if ((mask & (1u << 11u)) != 0u) {
        minDistance = min(minDistance, distanceToLineSegment(point, float2(0.0, 0.78), float2(0.0, -0.78)));
    }

    return minDistance;
}

static float maskedGlyphDistance(float2 point, uint mask) {
    return maskedSegmentDistance(point, mask);
}

static float glyphDistance(float2 point, uint glyphKind) {
    switch (glyphKind) {
        case 0u: // 0
            return maskedGlyphDistance(point, (1u << 0u) | (1u << 1u) | (1u << 2u) | (1u << 4u) | (1u << 5u) | (1u << 6u));
        case 1u: // 1
            return maskedGlyphDistance(point, (1u << 2u) | (1u << 5u));
        case 2u: // 2
            return maskedGlyphDistance(point, (1u << 0u) | (1u << 2u) | (1u << 3u) | (1u << 4u) | (1u << 6u));
        case 3u: // 3
            return maskedGlyphDistance(point, (1u << 0u) | (1u << 2u) | (1u << 3u) | (1u << 5u) | (1u << 6u));
        case 4u: // 4
            return maskedGlyphDistance(point, (1u << 1u) | (1u << 2u) | (1u << 3u) | (1u << 5u));
        case 5u: // 5
            return maskedGlyphDistance(point, (1u << 0u) | (1u << 1u) | (1u << 3u) | (1u << 5u) | (1u << 6u));
        case 6u: // 6
            return maskedGlyphDistance(point, (1u << 0u) | (1u << 1u) | (1u << 3u) | (1u << 4u) | (1u << 5u) | (1u << 6u));
        case 7u: // 7
            return maskedGlyphDistance(point, (1u << 0u) | (1u << 2u) | (1u << 5u));
        case 8u: // 8
            return maskedGlyphDistance(point, (1u << 0u) | (1u << 1u) | (1u << 2u) | (1u << 3u) | (1u << 4u) | (1u << 5u) | (1u << 6u));
        case 9u: // 9
            return maskedGlyphDistance(point, (1u << 0u) | (1u << 1u) | (1u << 2u) | (1u << 3u) | (1u << 5u) | (1u << 6u));
        case 10u: // slash
            return distanceToLineSegment(point, float2(-0.50, 0.74), float2(0.50, -0.74));
        case 11u: // colon
            return min(
                distanceToCircle(point, float2(0.0, 0.34), 0.12),
                distanceToCircle(point, float2(0.0, -0.34), 0.12)
            );
        case 12u: // dot
            return distanceToCircle(point, float2(0.0, -0.58), 0.11);
        case 13u: // A
            return maskedGlyphDistance(point, (1u << 0u) | (1u << 1u) | (1u << 2u) | (1u << 3u) | (1u << 4u) | (1u << 5u));
        case 14u: // E
            return maskedGlyphDistance(point, (1u << 0u) | (1u << 1u) | (1u << 3u) | (1u << 4u) | (1u << 6u));
        case 15u: // R
            return maskedGlyphDistance(point, (1u << 0u) | (1u << 1u) | (1u << 2u) | (1u << 3u) | (1u << 4u) | (1u << 10u));
        case 16u: // S
            return maskedGlyphDistance(point, (1u << 0u) | (1u << 1u) | (1u << 3u) | (1u << 5u) | (1u << 6u));
        case 17u: // T
            return maskedGlyphDistance(point, (1u << 0u) | (1u << 11u));
        default:
            return 10.0;
    }
}

fragment float4 raceHUDGlyphFragmentMain(
    RaceHUDRasterizerData in [[stage_in]],
    constant RaceHUDGlyphUniforms& uniforms [[buffer(0)]]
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
