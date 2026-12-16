// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The layered blends' vertex halves beyond scene_uvs.slang: the alpha-tested,
// box-tiled, world-position and wobbling variants, and the scene's vertex
// animations (vertex::IAnim on instanced_anim_vs_main).

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

/// uv0 raw and through the first transform (`_bidirectionalXY_directionalZ`).
public struct Uv0FirstUvs : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        float2 uv0 = v.texcoord0().xy;
        o.setTexcoord7(float4(uv0, 0.0, 0.0));
        o.setTexcoord8(float4(uvTransform(0, uv0), 0.0, 0.0));
    }
};

namespace diablo4::vertex
{
/// The two layers' maps of `_tilingScaleBB` (Layered2TilingScaleUvs) from TEXCOORD8.
[ForceInline]
void layered2Maps(float2 uv0, float2 uv1, inout Interpolants o)
{
    o.setTexcoord8(float4(uvTransform(0, uv0), uvTransform(1, uv0)));
    o.setTexcoord9(float4(uvTransform(0, uv1), uvTransform(2, uv0)));
    o.setTexcoord10(float4(uvTransform(3, uv0), uvTransform(2, uv1)));
}

/// The one-layer blend tiled by the appearance's box (`_tilingScaleBB`): the box
/// in world space through the world rows @p row0..row2, then both raw UV sets.
[ForceInline]
void layeredBoxUvs(VertexIn v, float4 row0, float4 row1, float4 row2, inout Interpolants o)
{
    o.setTexcoord7(boxInWorld(row0, row1, row2));
    o.setTexcoord8(float4(v.texcoord0().xy, 0.0, 0.0));
    o.setTexcoord9(float4(v.texcoord1().xy, 0.0, 0.0));
}

/// The world rows' 3×3 applied to @p direction: a direction, without the translation.
float3 worldTurn(float4 row0, float4 row1, float4 row2, float3 direction)
{
    return float3(mad(row0.z, direction.z, mad(row0.y, direction.y, row0.x * direction.x)),
                  mad(row1.z, direction.z, mad(row1.y, direction.y, row1.x * direction.x)),
                  mad(row2.z, direction.z, mad(row2.y, direction.y, row2.x * direction.x)));
}
} // namespace diablo4::vertex

/// The alpha-tested two-layer blend: the raw uv0 for the mask, then the two layers' maps.
public struct Layered2AlphaTestUvs : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        float2 uv0 = v.texcoord0().xy;
        o.setTexcoord7(float4(uv0, 0.0, 0.0));
        vertex::layered2Maps(uv0, v.texcoord1().xy, o);
    }
};

/// The scene's: a fourth interpolant carries uv0 through the first transform.
public struct LayeredTilingScaleUvs : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        vertex::layeredBoxUvs(v, v.texcoord5(), v.texcoord6(), v.texcoord7(), o);
        o.setTexcoord10(float4(uvTransform(0, v.texcoord0().xy), 0.0, 0.0));
    }
};

/// The prop's, through the object's world rows.
public struct PropLayeredTilingScaleUvs : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        float3x4 world = draw::world();
        vertex::layeredBoxUvs(v, world[0], world[1], world[2], o);
    }
};

/// The two-layer world-position blend tiled by the box (`_worldPositionBlend_tilingScaleBB`).
public struct Layered2WorldBlendBoxUvs : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        o.setTexcoord7(vertex::boxInWorld(v.texcoord5(), v.texcoord6(), v.texcoord7()));
        float2 uv0 = v.texcoord0().xy, uv1 = v.texcoord1().xy;
        o.setTexcoord8(float4(uvTransform(0, uv0), uvTransform(1, uv0)));
        o.setTexcoord9(float4(uvTransform(2, uv0), uvTransform(1, uv1)));
        o.setTexcoord10(float4(uvTransform(3, uv0), uvTransform(3, uv1)));
    }
};

/// The two-layer blend that varies by where the instance stands
/// (`_worldPositionVariation`): Layered2SoftBlendUvs, then a number in [0, 1)
/// hashed from the instance's position at the variation's scale.
public struct Layered2VariationUvs : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        Layered2SoftBlendUvs.vertex(v, o);
        float3 cell = frac(mat(EnvWorldSpaceVariationScale) * float3(v.texcoord5().w, v.texcoord6().w, v.texcoord7().w));
        float sum = dot(cell, float3(1.0, 1.0, 1.0));
        o.setTexcoord11(float4(hash(sum), 0.0, 0.0, 0.0));
    }
};

/// The second layer fading in along the world's Z (`_WorldZGradient`): the
/// object-space position, the raw uv0 and the two layers' maps, then the box's
/// top or bottom (whichever the flipped normal matrix's third row points up to)
/// and the position, both turned into the world's axes.
public struct Layered2WorldZGradientUvs : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        float4 p = v.position();
        o.setTexcoord7(p);
        float2 uv0 = v.texcoord0().xy, uv1 = v.texcoord1().xy;
        o.setTexcoord8(float4(uv0, 0.0, 0.0));
        o.setTexcoord9(float4(uvTransform(0, uv0), uvTransform(1, uv0)));
        o.setTexcoord10(float4(uvTransform(1, uv1), uvTransform(2, uv0)));
        o.setTexcoord11(float4(uvTransform(2, uv1), 0.0, 0.0));

        float3 up = mad(v.texcoord15().xyz, mat(SecondLayerFlip) * 2.0 + -1.0, 0.0);
        float3 side = clamp(float3(sign(up)), 0.0, 1.0);
        bool custom = mat(UseCustomBBox) > 0.5;
        float3 high = custom ? float3(mat(CustomBBoxXMax), mat(CustomBBoxYMax), mat(CustomBBoxZMax)) : actor::boundsMax().xyz;
        float3 low = custom ? float3(mat(CustomBBoxXMin), mat(CustomBBoxYMin), mat(CustomBBoxZMin)) : actor::boundsMin().xyz;
        float4 row0 = v.texcoord5(), row1 = v.texcoord6(), row2 = v.texcoord7();
        float3 edge = vertex::worldTurn(row0, row1, row2, lerp(low, high, side));
        float3 at = vertex::worldTurn(row0, row1, row2, p.xyz);
        o.setTexcoord12(float4(edge, at.x));
        o.setTexcoord13(float4(at.yz, 0.0, 0.0));
    }
};

/// The wobbling two-layer blend (`_vertAnim_wobble`): the raw uv0, the vertex's
/// wobble stream (TEXCOORD16) as it is, then the two layers' maps.
public struct Layered2WobbleUvs : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        float2 uv0 = v.texcoord0().xy, uv1 = v.texcoord1().xy;
        o.setTexcoord7(float4(uv0, 0.0, 0.0));
        o.setTexcoord8(v.texcoord16());
        o.setTexcoord9(float4(uvTransform(0, uv0), uvTransform(1, uv0)));
        o.setTexcoord10(float4(uvTransform(1, uv1), uvTransform(2, uv0)));
        o.setTexcoord11(float4(uvTransform(3, uv0), uvTransform(2, uv1)));
    }
};

/// The wobbling blend with the albedo alone on its second layer: both raw UV
/// sets, the wobble stream, then uv0 through the first transform.
public struct Layered2AlbedoOnlyWobbleUvs : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        o.setTexcoord7(float4(v.texcoord0().xy, 0.0, 0.0));
        o.setTexcoord8(float4(v.texcoord1().xy, 0.0, 0.0));
        o.setTexcoord9(v.texcoord16());
        o.setTexcoord10(float4(uvTransform(0, v.texcoord0().xy), 0.0, 0.0));
    }
};

/// `_vertAnim_wobble`: the piece sways about one axis and bobs along its Z,
/// each vertex's phase offset by its random (TEXCOORD16.w). With the world's up
/// it turns in the YZ plane; otherwise in XZ, its X taking the place of Y.
public struct VertexWobble : vertex::IAnim
{
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float phase = mat(RandomRange) * v.texcoord16().w;
        float angle = cos(mad(scene::time(), mat(EnvRotationSpeed), phase)) * mat(Rotation);
        float bob = sin(mad(scene::time(), mat(EnvVerticalSpeed), phase)) * mat(EnvVertexOffsetUpMultiplier);
        float sinA = sin(angle), cosA = cos(angle);
        float2 xz = float2(dot(position.xz, float2(cosA, sinA)), dot(position.xz, float2(-sinA, cosA)));
        float2 yz = float2(dot(position.yz, float2(cosA, -sinA)), dot(position.yz, float2(sinA, cosA)));
        bool worldUp = mat(EnvStaticUseWorldUp) > 0.5;
        position = float3(worldUp ? position.x : position.y, worldUp ? yz.x : xz.x, bob + (worldUp ? yz.y : xz.y));
    }
};

/// `_linearBloat`: a swelling runs from the bloat's start to its end and wraps,
/// pushing the surface out along its normal within a unit of it. Each instance
/// starts at its own point of the run, from its world rows' sum [inferred: a
/// per-instance noise]; with the random strength on, that number also picks the
/// push between its minimum and full strength.
public struct VertexLinearBloat : vertex::IAnim
{
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float4 row0 = v.texcoord5(), row1 = v.texcoord6(), row2 = v.texcoord7();
        float noise = dot(float3(row0.w + row0.z, row1.w + row1.z, row2.w + row2.z), float3(1.0, 1.0, 1.0)) *
                      mat(EnvWorldNoiseMult);
        float run = frac(scene::time() * mat(Speed) + noise);
        float3 start = float3(mat(EnvBloatStartPosX), mat(EnvBloatStartPosY), mat(EnvBloatStartPosZ));
        float3 end = float3(mat(EnvBloatEndPosX), mat(EnvBloatEndPosY), mat(EnvBloatEndPosZ));
        float3 fromRun = (position - start) - (end - start) * run;
        float mask = saturate(pow(1.0 - sqrt((fromRun.z * fromRun.z + fromRun.y * fromRun.y) + fromRun.x * fromRun.x),
                                  mat(EnvBloatMaskContrast)));
        float strength = mat(VertexOffsetStrength);
        float push = mat(EnvStaticUseRandomStrength) > 0.5
                         ? lerp(strength, strength * mat(VertexOffsetMinMult), frac(noise)) : strength;
        position = (mask * normal) * push + position;
    }
};
