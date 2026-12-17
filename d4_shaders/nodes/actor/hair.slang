// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The strands' nodes: their dither, frost, noise, shading and colours, which feathers,
// holographic manes and the cinematics' hair read too.

#include "prelude.slangh"

/// The hair's frost: the vertex mask raised by a quarter, the coarse noise's tiling.
public static const float kHairFrostRaise = 0.25;
public static const float kHairFrostTiling = 14.0;
/// The dither's range at most.
public static const float kDitherRangeMax = 0.996;

/// The strands' tangent weight where the program has no flow map: the map's default red
/// (0.60976), doubled and less one, folded into the noise.
static const float kHairUnflowedTangent = 0.21952;
/// The edge mask's sharpness where the program fixes its amount (the default, 0.1).
static const float kHairEdgeSharpness = 10.0;
/// The specular reflectance at its default, 0.5, in RT2.y's low five bits.
static const float kHairReflectanceDefault = 0.0627451;
/// Keeps a screen-space flow frame's scale finite.
static const float kFlowFrameEpsilon = 0.001;

/// The cotangent frame of a UV set from the screen derivatives, as the cloth's flow and the
/// strands take it: its bitangent, and one over the larger of its two axes' lengths.
public struct ScreenFlowFrame
{
    public float3 bitangent;
    public float invMax;
    [ForceInline] public __init(float3 viewPos, float2 uv, float3 normal)
    {
        float3 dpdx = ddxCoarse(viewPos), dpdy = ddyCoarse(viewPos);
        float2 duvdx = ddxCoarse(uv), duvdy = ddyCoarse(uv);
        float3 dpdyPerp = cross(dpdy, normal), dpdxPerp = cross(normal, dpdx);
        float3 tangent = dpdxPerp * duvdy.x + dpdyPerp * duvdx.x;
        bitangent = dpdxPerp * duvdy.y + dpdyPerp * duvdx.y;
        invMax = 1.0 / (sqrt(max(dot(tangent, tangent), dot(bitangent, bitangent))) + kFlowFrameEpsilon);
    }
};

/// CBActor rows 8 and 9: the hair's colour sets (an NPC's one, `_2uv`'s two) as RGB8
/// bytes, root (x), tip (y) and middle (z) [inferred: the dyes; writer not traced].
float3 hairDyeBytes(uint row, uint column)
{
    uint packed = asuint(gActor[row][column]);
    return float3(float(packed & 255u), float((packed >> 8) & 255u), float((packed >> 16) & 255u));
}

/// The frost: as the NPCs' surface's, its coarse noise finer and the vertex mask raised
/// by a quarter.
float hairFrost(float4 obj, float2 uv0, float ao, float vertexMask)
{
    float high = powExp2(saturate((saturate(vertexMask) + kHairFrostRaise) * 2.0), kFrostHighPower);
    float coarse = sampleMap(actor::frostNoiseMap, obj.xy * kHairFrostTiling).x *
                   saturate(saturate(1.0 - powExp2(ao, kFrostCavityPower)) * high + high);
    float base = sampleMap(actor::frostNoiseMap, mad(uv0, 2.0, actor::frostScroll())).x;
    return actor::surfaceState().y *
           saturate((coarse * base) *
                    saturate(powExp2(actor::boundsAt(obj, 2) * kFrostHeightScale, kFrostHeightPower)));
}

/// The coverage, dithered: kept where it reaches the blue noise (stepped by the golden
/// ratio each frame), spread about a half by the material's range.
float hairDither(float coverage, float2 screen)
{
    float noise = blueNoiseAt(screen);
    float threshold = (min(mat(DitheredAlphaNoiseRangeScale), kDitherRangeMax) * 0.5) *
                          toSigned(frac(scene::frameCount() * kGoldenRatio + noise)) + 0.5;
    return coverage >= threshold ? 1.0 : 0.0;
}

/// The strand's weights on the tangent (x) and bitangent (y): the flow map's, and a noise.
float2 hairStrandWeights(float2 noiseUv, float2 flowUv)
{
    float noise = toSigned(sampleMap(actor::hairNoiseMap, noiseUv).x) * mat(HairNoiseScale) - 1.0;
    float2 flow = sampleMap(flowMap, flowUv).xy * 2.0;
    return float2(noise + flow.x, noise + flow.y);
}

/// The noise alone, on the hair's noise map.
float hairNoise(float2 noiseUv) { return (toSigned(sampleMap(actor::hairNoiseMap, noiseUv).x)) * mat(HairNoiseScale); }

/// "Hair Emissive Color Source": 1 the emissive colour map, else the material's colour.
float3 hairEmissiveColor(float2 uv)
{
    float source = mat(HairEmissiveColorSource);
    return source == ColorSource.Constant ? mat(HairEmissiveColor).xyz
         : source == ColorSource.Texture ? sampleMap(actor::hairEmissiveColorMap, uv).xyz
         : mat(HairEmissiveColor).xyz;
}

/// "Hair Roughness Source": 1 the roughness map (@p map, 0 where the program has none),
/// else the material's roughness.
float hairRoughness(float map)
{
    float source = mat(HairRoughnessSource);
    return source == RoughnessSource.Constant ? mat(HairRoughness)
         : source == RoughnessSource.Texture ? map
         : mat(HairRoughness);
}

/// RT2.y: the scattering's three bits over @p reflectance, the specular reflectance's five.
float hairShading(float reflectance) { return gbuffer::byteTop3(mat(HairScattering)) + reflectance; }

float hairReflectance() { return gbuffer::byteLow5(mat(HairSpecularReflectance)); }

/// The NPCs' emissive colour and emission, and their strands' flow map.
float3 npcHairEmissiveTint(float3 color, float emMask, float2 uv)
{
    return lerp(color, hairEmissiveColor(uv), mat(HairEmissiveColorLerp) * emMask);
}

float npcHairEmissive(float emMask) { return (mat(HairEmissiveTextureMultiplier) * emMask) *
    mat(HairEmissiveMultiplier); }

/// "Hair Color Source": 1 the dye's colour, 2 the dye's times the material's, else the
/// material's.
float3 npcHairColor(uint column, float3 material)
{
    float3 dye = hairDyeBytes(8u, column) * kByteStep;
    float source = mat(HairColorSource);
    return source == HairColor.Material ? material
         : source == HairColor.Dye ? dye
         : source == HairColor.DyeTimesMaterial ? dye * material
         : material;
}

/// The strand's weights where the program has no flow map, from the hair noise alone.
float2 hairStrandWeightsUnflowed(float noise) { return float2(noise + kHairUnflowedTangent, noise + 1.0); }

/// The edge mask, from |dot(view, vertex normal)|, its amount fixed at the default.
float hairEdgeFixed(float facing) { return saturate(facing * kHairEdgeSharpness); }

/// The strand along the vertex tangent frame.
float3 hairTangentStrand(float2 weights, float4 tangent, float3 bitangent)
{
    return weights.x * tangent.xyz + bitangent * weights.y;
}

/// The strand along the first UV's screen-space bitangent, @p normal the final normal
/// (normalised): as the cloth's flow, the bitangent scaled by the larger of its frame's
/// two axes.
float3 hairScreenStrand(float2 weights, float3 normal, float4 tangent, Interpolants i)
{
    actor::Pixel px = actor::Pixel(i);
    ScreenFlowFrame flowFrame = ScreenFlowFrame(px.viewPos, px.uv0.xy, normal);
    return (flowFrame.bitangent * weights.y) * flowFrame.invMax + weights.x * tangent.xyz;
}

/// Where a hair program's maps sit.
public interface IHairUvs
{
    static float2 normalUv(Interpolants i);
    static float2 aoUv(Interpolants i);
    static float2 emissiveMaskUv(Interpolants i);
    static float2 emissiveUv(Interpolants i);
    static float2 noiseUv(Interpolants i);
    static float2 flowUv(Interpolants i);
}

/// An NPC hair program: where its maps sit, its coverage, strand frame and emission.
public interface INpcHairPolicy
{
    associatedtype Uvs : IHairUvs;
    /// The roughness map's red, 0 where the program has none.
    static float roughnessMap(Interpolants i) { return 0.0; }
    /// The coverage, before the facing's edge mask (@p albedoAlpha the albedo map's).
    static float coverage(float albedoAlpha, Interpolants i) { return albedoAlpha * i.color0().x; }
    /// The edge mask, from |dot(view, vertex normal)|.
    static float edge(float facing) { return hairEdgeFixed(facing); }
    /// The strand from its weights, @p normal the final normal (normalised).
    static float3 strand(float2 weights, float3 normal, float4 tangent, float3 bitangent, Interpolants i)
    {
        return hairTangentStrand(weights, tangent, bitangent);
    }
    /// The strand's weights on the tangent (x) and bitangent (y).
    static float2 strandWeights(float2 noiseUv, float2 flowUv) { return hairStrandWeights(noiseUv, flowUv); }
    /// The colour toward the emissive colour by the emissive mask.
    static float3 emissiveTint(float3 color, float emMask, float2 emissiveUv)
    {
        return npcHairEmissiveTint(color, emMask, emissiveUv);
    }
    /// The emission from the emissive mask.
    static float emissive(float emMask) { return npcHairEmissive(emMask); }
    /// The specular reflectance's bits of RT2.y.
    static float reflectance() { return hairReflectance(); }
}

