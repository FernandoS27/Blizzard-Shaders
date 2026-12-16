// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The effects the world lays over an actor's surface: frost, blood and wetness.
// Each knows how much of it covers a point and what it does there to the colour,
// metal and roughness a graph writes. A new effect implements ISurfaceEffect.
//
// A method that stands for a node the graphs called stays a call; one that stands
// for an expression they wrote inline is [ForceInline], so dxc sees the same shape.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

namespace diablo4::actor
{
/// The roughness frost and blood lay over a surface, as much as they cover it.
public static const float kFrostRoughness = 0.800000012;
public static const float kBloodRoughness = 0.100000001;

/// The frost's colour (the jelly goblins' crust is the same grey).
public static const float3 kFrostTint = float3(0.267358005, 0.363604009, 0.388909996);

/// How much of a surface's emission blood hides where it covers it.
public static const float kBloodEmissionHidden = 0.920000017;

/// The red an albedo turns to under the bosses' and the IGC programs' own blood (its
/// green and blue go to none), and how those programs boost the blood map's contrast.
public static const float kBloodRed = 0.0511219986;
public static const float kBloodBoost = 1.29999995;

/// The blood's fade toward the bounds' sides: where sin(u pi) sin(v pi) (the graphs'
/// 3.14) drops under the start, over a tenth.
public static const float kBloodEdgePi = 3.1400001;
public static const float kBloodEdgeStart = 0.899999976;
public static const float kBloodEdgeScale = 9.99999809;

/// How much wetness darkens an albedo at most (before metalness spares it).
public static const float kWetDarkening = 0.649999976;
/// How much of a hair's roughness full wetness takes away.
public static const float kHairWetSmoothing = 0.600000024;

/// An effect laid over a surface: what it makes of the albedo, the metalness and the
/// roughness written where it covers it.
public interface ISurfaceEffect
{
    float3 albedo(float3 color);
    float metal(float metalness);
    float roughness(float roughness);
}

/// The ice map's xy (tex49) over the object's xy, the frost normals' source.
public float2 iceTexel(float4 objectPos) { return sampleMap(tex49, objectPos.xy * 3.0).xy; }

/// How much frost covers a point, before the frozen state (CBActor 61.y) scales it:
/// three reads of the frost map (a scrolling one, a fine one where the vertex mask
/// passes a tenth, a coarse one by @p coarseWeight), rising up the bounds.
float frostCoverBy(float vertexMask, float coarseWeight, float4 objectPos, float2 uv0)
{
    float low = saturate((vertexMask - 0.100000001) * 2.0);
    float fine = low * sampleMap(tex46, objectPos.xy * 1.25).x;
    float coarse = sampleMap(tex46, objectPos.xy * 2.5).x * coarseWeight;
    float scrolled = sampleMap(tex46, mad(uv0, 2.0, frostScroll())).x;
    return saturate(scrolled * (coarse + low * 0.699999988 * (fine * fine)) *
                    saturate(powExp2(boundsAt(objectPos, 2) * 1.25, 10.0)));
}

/// The coarse frost where the vertex mask passes 0.35, more where @p ao is open.
public float frostCover(float vertexMask, float ao, float4 objectPos, float2 uv0)
{
    float high = powExp2(saturate((saturate(vertexMask) - 0.349999994) * 2.0), 5.0);
    return frostCoverBy(vertexMask, saturate(saturate(1.0 - powExp2(ao, 15.0)) * high + high), objectPos, uv0);
}

/// frostCover with the occlusion left out.
public float frostCoverFlat(float vertexMask, float4 objectPos, float2 uv0)
{
    return frostCoverBy(vertexMask, saturate(powExp2(saturate((saturate(vertexMask) - 0.349999994) * 2.0), 5.0)),
                          objectPos, uv0);
}

/// Frost: a grey crust that bares the metal, roughens the surface and bends its
/// normal toward the ice map.
public struct Frost : ISurfaceEffect
{
    /// How much frost covers the point, 0..1.
    public float cover;

    [ForceInline] public __init(float cover) { this.cover = cover; }

    /// @p color toward kFrostTint.
    public float3 albedo(float3 color) { return lerp(color, kFrostTint, cover); }

    /// The metal boosted (boostedMetal), then bared.
    public float metal(float metalness)
    {
        float boosted = boostedMetal(metalness);
        return boosted - boosted * cover;
    }

    /// @p roughness toward kFrostRoughness.
    public float roughness(float roughness) { return lerp(roughness, kFrostRoughness, cover); }

    /// The tangent-space @p normal toward the ice map's normal.
    public float3 normal(float3 normal, float4 objectPos)
    {
        float2 ice = iceTexel(objectPos);
        float2 iceXy = ice * 2.0 - 1.0;
        return float3(cover * ((-0.200000003 - normal.x) + ice.x * 0.400000006) + normal.x,
                      cover * ((-0.200000003 - normal.y) + ice.y * 0.400000006) + normal.y,
                      cover * ((1.0 - normal.z) + (normalZ(iceXy) - 1.0) * 0.200000003) + normal.z);
    }

    /// normal for the graphs that keep the normal map's texel doubled, @p raw
    /// (= @p baseXy + 1), and the normal's z apart: the same blend, as the game's
    /// compiler left it for them.
    public float3 normalFromRaw(float2 raw, float2 baseXy, float baseZ, float4 objectPos)
    {
        float2 ice = iceTexel(objectPos);
        float2 iceXy = ice * 2.0 - 1.0;
        return float3(cover * ((0.800000012 - raw.x) + ice.x * 0.400000006) + baseXy.x,
                      cover * ((0.800000012 - raw.y) + ice.y * 0.400000006) + baseXy.y,
                      cover * ((1.0 - baseZ) + (normalZ(iceXy) - 1.0) * 0.200000003) + baseZ);
    }
};

/// Blood: the material's blood colour over the albedo, smoothing the surface and
/// hiding its emission. It leaves the metal to the graph (some bare it, some don't).
public struct Blood : ISurfaceEffect
{
    /// How much blood covers the point, 0..1 times the blood colour's alpha.
    public float cover;

    [ForceInline] public __init(float cover) { this.cover = cover; }

    /// The blood map laid around the bounds (angle, height), fading toward the bounds'
    /// sides, scaled by the actor's bloodiness and the material's @p bias, times the
    /// blood colour's alpha (@p colorAlpha).
    public __init(Texture2D<float4> bloodMap, float4 objectPos, float bias, float colorAlpha)
    {
        float bu = boundsAt(objectPos, 0), bv = boundsAt(objectPos, 1);
        float edge = saturate((sin(bu * kBloodEdgePi) * sin(bv * kBloodEdgePi) - kBloodEdgeStart) * kBloodEdgeScale);
        float angle = boundsAngle(objectPos);
        float height = 1.0 - boundsAt(objectPos, 2);
        float2 grad = float2(seamlessTurns(angle), height);
        float sampled = bloodMap.SampleGrad(d4Sampler0, float2(angle * 2.0, height * 2.0), ddxCoarse(grad), ddyCoarse(grad)).x;
        cover = colorAlpha * saturate((1.0 - edge * edge * (3.0 - edge * 2.0)) * (bloodiness() + bias) * sampled);
    }

    /// @p color toward the material's BloodColor.
    [ForceInline] public float3 albedo(float3 color) { return lerp(color, mat(BloodColor).xyz, cover); }

    [ForceInline] public float metal(float metalness) { return metalness; }

    /// @p roughness toward kBloodRoughness.
    public float roughness(float roughness) { return lerp(roughness, kBloodRoughness, cover); }

    /// The share of the emission blood leaves.
    public float emissionScale() { return 1.0 - clamp(cover, 0.0, 1.0) * kBloodEmissionHidden; }
};

/// How a template's surfaces answer wetness: how much it darkens the albedo and
/// smooths the roughness, metal sparing 30% of both.
public enum WetResponse
{
    Hero,    ///< the hero's and most templates
    Monster, ///< the monster and skin templates, darkened and smoothed less
    Item,    ///< items: darkened as the hero, smoothed the most
}

/// Wetness: how wet the actor is, and how its surfaces answer it. Not an
/// ISurfaceEffect: it scales the albedo and roughness by factors the metalness sets.
public struct Wetness
{
    /// How wet the actor is (its state plus the material's WetnessBias), 0..1.
    public float amount;
    float darkenBase, darkenSpared, smoothBase, smoothMetal;

    [ForceInline] public __init(WetResponse response)
    {
        amount = wetness();
        answer(response);
    }

    /// The same wetness as @p response answers it.
    [ForceInline] public Wetness answering(WetResponse response)
    {
        Wetness w = this;
        w.answer(response);
        return w;
    }

    [ForceInline] [mutating] void answer(WetResponse response)
    {
        switch (response)
        {
        case WetResponse.Hero:
            darkenBase = 0.800000012; darkenSpared = 0.24000001;
            smoothBase = 0.280000031; smoothMetal = 0.0840000138;
            break;
        case WetResponse.Monster:
            darkenBase = 0.600000024; darkenSpared = 0.180000007;
            smoothBase = 0.360000014; smoothMetal = 0.108000003;
            break;
        case WetResponse.Item:
            darkenBase = 0.800000012; darkenSpared = 0.24000001;
            smoothBase = 0.600000024; smoothMetal = 0.180000007;
            break;
        }
    }

    /// The albedo's factor: darker the wetter, less so the more metal.
    public float darkening(float metalness)
    {
        return (saturate(darkenBase - metalness * darkenSpared) * -kWetDarkening) * amount + 1.0;
    }

    /// The roughness's factor: smoother the wetter, less so the more metal.
    public float smoothing(float metalness) { return amount * (metalness * smoothMetal - smoothBase) + 1.0; }

    /// A hair's @p color darkened by the whole kWetDarkening.
    [ForceInline] public float3 hairDarkened(float3 color) { return (1.0 - amount * kWetDarkening) * color; }

    /// A hair's @p roughness smoothed: up to kHairWetSmoothing of it goes.
    public float hairSmoothed(float roughness) { return roughness * (1.0 - amount * kHairWetSmoothing); }
};
} // namespace diablo4::actor
