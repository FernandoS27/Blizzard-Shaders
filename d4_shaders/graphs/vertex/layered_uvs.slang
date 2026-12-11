// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The layered blends' vertex halves beyond scene_uvs.slang: the alpha-tested,
// box-tiled, world-position and wobbling variants, and the scene's vertex
// animations (ID4VertexAnim on instanced_anim_vs_main).

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// uv0 raw and through the first transform (`_bidirectionalXY_directionalZ`).
public struct Uv0FirstUvs : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        float2 uv0 = v.texcoord0().xy;
        o.setTexcoord7(float4(uv0, 0.0, 0.0));
        o.setTexcoord8(float4(d4UvTransform(0, uv0), 0.0, 0.0));
    }
};

/// The two layers' maps of `_tilingScaleBB` (Layered2TilingScaleUvs) from TEXCOORD8.
[ForceInline]
void d4Layered2Maps(float2 uv0, float2 uv1, inout D4Interpolants o)
{
    o.setTexcoord8(float4(d4UvTransform(0, uv0), d4UvTransform(1, uv0)));
    o.setTexcoord9(float4(d4UvTransform(0, uv1), d4UvTransform(2, uv0)));
    o.setTexcoord10(float4(d4UvTransform(3, uv0), d4UvTransform(2, uv1)));
}

/// The alpha-tested two-layer blend: the raw uv0 for the mask, then the two layers' maps.
public struct Layered2AlphaTestUvs : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        float2 uv0 = v.texcoord0().xy;
        o.setTexcoord7(float4(uv0, 0.0, 0.0));
        d4Layered2Maps(uv0, v.texcoord1().xy, o);
    }
};

/// The one-layer blend tiled by the appearance's box (`_tilingScaleBB`): the box
/// in world space through the world rows @p w0..w2, then both raw UV sets.
[ForceInline]
void d4LayeredBoxUvs(D4VertexIn v, float4 w0, float4 w1, float4 w2, inout D4Interpolants o)
{
    o.setTexcoord7(d4BoxInWorld(w0, w1, w2));
    o.setTexcoord8(float4(v.texcoord0().xy, 0.0, 0.0));
    o.setTexcoord9(float4(v.texcoord1().xy, 0.0, 0.0));
}

/// The scene's: a fourth interpolant carries uv0 through the first transform.
public struct LayeredTilingScaleUvs : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        d4LayeredBoxUvs(v, v.texcoord5(), v.texcoord6(), v.texcoord7(), o);
        o.setTexcoord10(float4(d4UvTransform(0, v.texcoord0().xy), 0.0, 0.0));
    }
};

/// The prop's, through the object's world rows.
public struct PropLayeredTilingScaleUvs : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        float3x4 world = d4World();
        d4LayeredBoxUvs(v, world[0], world[1], world[2], o);
    }
};

/// The two-layer world-position blend tiled by the box (`_worldPositionBlend_tilingScaleBB`).
public struct Layered2WorldBlendBoxUvs : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        o.setTexcoord7(d4BoxInWorld(v.texcoord5(), v.texcoord6(), v.texcoord7()));
        float2 uv0 = v.texcoord0().xy, uv1 = v.texcoord1().xy;
        o.setTexcoord8(float4(d4UvTransform(0, uv0), d4UvTransform(1, uv0)));
        o.setTexcoord9(float4(d4UvTransform(2, uv0), d4UvTransform(1, uv1)));
        o.setTexcoord10(float4(d4UvTransform(3, uv0), d4UvTransform(3, uv1)));
    }
};

/// The two-layer blend that varies by where the instance stands
/// (`_worldPositionVariation`): Layered2SoftBlendUvs, then a number in [0, 1)
/// hashed from the instance's position at the variation's scale.
public struct Layered2VariationUvs : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        Layered2SoftBlendUvs.vertex(v, o);
        float3 cell = frac(mat(EnvWorldSpaceVariationScale) * float3(v.texcoord5().w, v.texcoord6().w, v.texcoord7().w));
        float sum = dot(cell, float3(1.0, 1.0, 1.0));
        float period = dot(float2(sum, sum), float2(23.1406918, 2.66514421)) * 256.0 + 1.00000001e-07;
        o.setTexcoord11(float4(frac(cos(fmod(123456792.0, period))), 0.0, 0.0, 0.0));
    }
};

/// The world rows' 3×3 applied to @p p: a direction, without the translation.
float3 d4WorldTurn(float4 w0, float4 w1, float4 w2, float3 p)
{
    return float3(mad(w0.z, p.z, mad(w0.y, p.y, w0.x * p.x)), mad(w1.z, p.z, mad(w1.y, p.y, w1.x * p.x)),
                  mad(w2.z, p.z, mad(w2.y, p.y, w2.x * p.x)));
}

/// The second layer fading in along the world's Z (`_WorldZGradient`): the
/// object-space position, the raw uv0 and the two layers' maps, then the box's
/// top or bottom (whichever the flipped normal matrix's third row points up to)
/// and the position, both turned into the world's axes.
public struct Layered2WorldZGradientUvs : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        float4 p = v.position();
        o.setTexcoord7(p);
        float2 uv0 = v.texcoord0().xy, uv1 = v.texcoord1().xy;
        o.setTexcoord8(float4(uv0, 0.0, 0.0));
        o.setTexcoord9(float4(d4UvTransform(0, uv0), d4UvTransform(1, uv0)));
        o.setTexcoord10(float4(d4UvTransform(1, uv1), d4UvTransform(2, uv0)));
        o.setTexcoord11(float4(d4UvTransform(2, uv1), 0.0, 0.0));

        float3 up = mad(v.texcoord15().xyz, mat(SecondLayerFlip) * 2.0 + -1.0, 0.0);
        float3 side = clamp(float3(sign(up)), 0.0, 1.0);
        bool custom = mat(UseCustomBBox) > 0.5;
        float3 high = custom ? float3(mat(CustomBBoxXMax), mat(CustomBBoxYMax), mat(CustomBBoxZMax)) : d4BoundsMax().xyz;
        float3 low = custom ? float3(mat(CustomBBoxXMin), mat(CustomBBoxYMin), mat(CustomBBoxZMin)) : d4BoundsMin().xyz;
        float4 w0 = v.texcoord5(), w1 = v.texcoord6(), w2 = v.texcoord7();
        float3 edge = d4WorldTurn(w0, w1, w2, lerp(low, high, side));
        float3 at = d4WorldTurn(w0, w1, w2, p.xyz);
        o.setTexcoord12(float4(edge, at.x));
        o.setTexcoord13(float4(at.yz, 0.0, 0.0));
    }
};

/// The wobbling two-layer blend (`_vertAnim_wobble`): the raw uv0, the vertex's
/// wobble stream (TEXCOORD16) as it is, then the two layers' maps.
public struct Layered2WobbleUvs : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        float2 uv0 = v.texcoord0().xy, uv1 = v.texcoord1().xy;
        o.setTexcoord7(float4(uv0, 0.0, 0.0));
        o.setTexcoord8(v.texcoord16());
        o.setTexcoord9(float4(d4UvTransform(0, uv0), d4UvTransform(1, uv0)));
        o.setTexcoord10(float4(d4UvTransform(1, uv1), d4UvTransform(2, uv0)));
        o.setTexcoord11(float4(d4UvTransform(3, uv0), d4UvTransform(2, uv1)));
    }
};

/// The wobbling blend with the albedo alone on its second layer: both raw UV
/// sets, the wobble stream, then uv0 through the first transform.
public struct Layered2AlbedoOnlyWobbleUvs : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        o.setTexcoord7(float4(v.texcoord0().xy, 0.0, 0.0));
        o.setTexcoord8(float4(v.texcoord1().xy, 0.0, 0.0));
        o.setTexcoord9(v.texcoord16());
        o.setTexcoord10(float4(d4UvTransform(0, v.texcoord0().xy), 0.0, 0.0));
    }
};

/// `_vertAnim_wobble`: the piece sways about one axis and bobs along its Z,
/// each vertex's phase offset by its random (TEXCOORD16.w). With the world's up
/// it turns in the YZ plane; otherwise in XZ, its X taking the place of Y.
public struct VertexWobble : ID4VertexAnim
{
    public static bool lastPose() { return true; }
    public static void displace(D4VertexIn v, bool last, inout float3 p, inout float3 n)
    {
        float phase = mat(RandomRange) * v.texcoord16().w;
        float angle = cos(mad(d4Time(), mat(EnvRotationSpeed), phase)) * mat(Rotation);
        float bob = sin(mad(d4Time(), mat(EnvVerticalSpeed), phase)) * mat(EnvVertexOffsetUpMultiplier);
        float s = sin(angle), c = cos(angle);
        float2 xz = float2(dot(p.xz, float2(c, s)), dot(p.xz, float2(-s, c)));
        float2 yz = float2(dot(p.yz, float2(c, -s)), dot(p.yz, float2(s, c)));
        bool worldUp = mat(EnvStaticUseWorldUp) > 0.5;
        p = float3(worldUp ? p.x : p.y, worldUp ? yz.x : xz.x, bob + (worldUp ? yz.y : xz.y));
    }
};

/// `_linearBloat`: a swelling runs from the bloat's start to its end and wraps,
/// pushing the surface out along its normal within a unit of it. Each instance
/// starts at its own point of the run, from its world rows' sum [inferred: a
/// per-instance noise]; with the random strength on, that number also picks the
/// push between its minimum and full strength.
public struct VertexLinearBloat : ID4VertexAnim
{
    public static bool lastPose() { return true; }
    public static void displace(D4VertexIn v, bool last, inout float3 p, inout float3 n)
    {
        float4 w0 = v.texcoord5(), w1 = v.texcoord6(), w2 = v.texcoord7();
        float noise = dot(float3(w0.w + w0.z, w1.w + w1.z, w2.w + w2.z), float3(1.0, 1.0, 1.0)) * mat(EnvWorldNoiseMult);
        float run = frac(d4Time() * mat(Speed) + noise);
        float3 start = float3(mat(EnvBloatStartPosX), mat(EnvBloatStartPosY), mat(EnvBloatStartPosZ));
        float3 end = float3(mat(EnvBloatEndPosX), mat(EnvBloatEndPosY), mat(EnvBloatEndPosZ));
        float3 d = (p - start) - (end - start) * run;
        float mask = saturate(pow(1.0 - sqrt((d.z * d.z + d.y * d.y) + d.x * d.x), mat(EnvBloatMaskContrast)));
        float strength = mat(VertexOffsetStrength);
        float push = mat(EnvStaticUseRandomStrength) > 0.5
                         ? lerp(strength, strength * mat(VertexOffsetMinMult), frac(noise)) : strength;
        p = (mask * n) * push + p;
    }
};
