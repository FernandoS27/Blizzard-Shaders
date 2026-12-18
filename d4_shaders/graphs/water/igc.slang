// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The IGC blood drawn with the water (V5 round 4, layer 18). `IGC_actor_water_pbr_blood_VAT`
// and `_VAT3`: the flat water's bent scene, as deep as the vertex's baked value puts it between
// the material's two distances, lit by a rim and that value. The `gbuff` blood: two colours.

#include "prelude.slangh"
__include "graphs/vertex/env/prop_motion";

namespace diablo4::water
{
/// The rim's power, and the static blood's and the glob's sharper one.
static const float kIgcRimPower = 3.0;
static const float kIgcSharpRimPower = 4.0;
/// What the glow is scaled by before it is written.
static const float kIgcGlowScale = 0.55;

/// The static IGC water's baked value, painted [inferred: tex104].
public property Texture2D<float4> bakedValueMap { get { return tex104; } }

/// One minus the facing of the view (both normalised twice, as the programs do).
float viewRim(Interpolants i)
{
    float3 view = normalize(-i.viewPosition());
    return 1.0 - dot(normalize(view), normalize(i.viewNormal()));
}

/// The IGC water's surface: @p glowValue lights it, @p depthValue puts its depth.
Surface igcSurface(Interpolants i, float glowValue, float depthValue)
{
    float glow = (mat(IGCLerpMin) + mat(FresnelPower) * powExp2(viewRim(i), kIgcRimPower)) +
                 glowValue * kInvGamma * (mat(IGCLerpMax) - mat(IGCLerpMin));
    float depth = lerp(mat(EnvDepthDistance2), mat(EnvDepthDistance1), depthValue);
    Surface s;
    s.albedo = refracted(leanedUv(i)) * absorbedThrough(mat(WaterTranslucency).xyz, depth);
    s.roughness = mat(Roughness);
    s.metal = gbuffer::encodeMetalOver(mat(Metalness), mat(IGCSpecularIntensity));
    s.ao = 1.0;
    s.normal = i.viewNormal();
    s.emission = glow * kIgcGlowScale;
    s.coverage = 1.0;
    s.alpha = 1.0;
    return s;
}
} // namespace diablo4::water

/// Where the vertex half put the baked value: the glow's and the depth's.
public interface IWaterHeldUvs
{
    static float glowValue(Interpolants i);
    static float depthValue(Interpolants i);
}

/// `_VAT3`'s: TEXCOORD8.x for both.
public struct WaterHeldAt8Uvs : IWaterHeldUvs
{
    public static float glowValue(Interpolants i) { return i.texcoord8().x; }
    public static float depthValue(Interpolants i) { return i.texcoord8().x; }
};

/// `_VAT`'s: TEXCOORD7's x and w (the same value twice).
public struct WaterHeldAt7Uvs : IWaterHeldUvs
{
    public static float glowValue(Interpolants i) { return i.texcoord7().x; }
    public static float depthValue(Interpolants i) { return i.texcoord7().w; }
};

public struct WaterIgcHeld<H : IWaterHeldUvs> : IViewGraph
{
    public static Surface evaluate(Interpolants i) { return water::igcSurface(i, H.glowValue(i), H.depthValue(i)); }
};

/// `IGC_actor_gbuff_pbr_blood_VAT3` and `_mblur_VAT`, drawn with the water: the blood's two
/// colours by the baked value, lit by the rim, dithered out where it meets the scene behind and
/// blended by the material's dissolve.
public struct WaterIgcBlood<H : IWaterHeldUvs> : IViewGraph
{
    /// What the baked value is scaled by before it picks the colour (1 / 0.45).
    static const float kValueGain = 2.2222223;

    public static Surface evaluate(Interpolants i)
    {
        float soft = forward::softFade(forward::depthGap(i.viewPosition().z, i.position().xy), mat(EnvMaskDistance));
        float kept = soft < ditherNoise(i.position().xy) ? 0.0 : 1.0;
        Surface s;
        s.albedo = lerp(mat(IGCBloodColor1).xyz, mat(IGCBloodColor2).xyz, clamp(H.glowValue(i) * kValueGain, 0.0, 1.0));
        s.roughness = mat(Roughness);
        s.metal = gbuffer::encodeMetalOver(mat(Metalness), mat(IGCSpecularIntensity));
        s.ao = 1.0;
        s.normal = i.viewNormal();
        s.emission = mat(FresnelPower) * powExp2(water::viewRim(i), water::kIgcRimPower);
        s.coverage = kept * i.fade();
        s.alpha = mat(AlphaDissolve);
        return s;
    }
};

/// `IGC_actor_gbuff_pbr_blood_static`, drawn with the water: the blood's two colours by a
/// sharper rim, unlit.
public struct WaterIgcBloodStatic : IViewGraph
{
    public static Surface evaluate(Interpolants i)
    {
        Surface s;
        float edge = mat(FresnelPower) * powExp2(water::viewRim(i), water::kIgcSharpRimPower);
        s.albedo = lerp(mat(IGCBloodColor1).xyz, mat(IGCBloodColor2).xyz, edge);
        s.roughness = mat(Roughness);
        s.metal = gbuffer::encodeMetalOver(mat(Metalness), mat(IGCSpecularIntensity));
        s.ao = 1.0;
        s.normal = i.viewNormal();
        s.emission = 0.0;
        s.coverage = 1.0;
        s.alpha = 1.0;
        return s;
    }
};

/// `IGC_actor_water_pbr_blood_glob_FBX`: the IGC water lit and deepened by the vertex colour's
/// largest weighted channel, the scene behind it brightened, dithered out where it meets the
/// scene behind.
public struct WaterIgcGlob : IViewGraph
{
    static const float kSoftSharpness = 12.5;
    /// What the scene behind is brightened by [inferred: the glob reads as lit liquid].
    static const float kSceneGain = 1000.0;

    public static Surface evaluate(Interpolants i)
    {
        float4 c = i.color0();
        float wet = max(max(mat(VertColorMultR) * c.x, mat(VertColorMultG) * c.y), mat(VertColorMultB) * c.z);
        float glow = (mat(IGCLerpMin) + mat(FresnelPower) * powExp2(water::viewRim(i), water::kIgcSharpRimPower)) +
                     (mat(IGCLerpMax) - mat(IGCLerpMin)) * wet;
        float depth = lerp(mat(EnvDepthDistance2), mat(EnvDepthDistance1), wet);
        float kept = water::softEdge(i, kSoftSharpness) < ditherNoise(i.position().xy) ? 0.0 : 1.0;
        Surface s;
        float3 through = water::absorbed(depth * kNegLog2E, mat(WaterTranslucency).xyz);
        s.albedo = water::dimmedScene(water::refracted(water::leanedUv(i)), kSceneGain, through);
        s.roughness = mat(Roughness);
        s.metal = gbuffer::encodeMetalOver(mat(Metalness), mat(IGCSpecularIntensity));
        s.ao = 1.0;
        s.normal = i.viewNormal();
        s.emission = glow * water::kIgcGlowScale * mat(EmissiveMultiplier);
        s.coverage = kept * i.fade();
        s.alpha = 1.0;
        return s;
    }
};

/// Where `IGC_actor_water_pbr_blood_static`'s vertex half put the baked value map's uv.
public struct WaterHeldMapUvs
{
    public static float2 held(Interpolants i) { return i.texcoord8().xy; }
};

/// `IGC_actor_water_pbr_blood_static`: the IGC water, its value from a map, its scene behind
/// shaded where a value noise over the world (the vertex half's bloat, recomputed here) swells,
/// and its tint stronger.
public struct WaterIgcStatic : IViewGraph
{
    /// The swell's power, how sharply it shades, and the shade's floor and range.
    static const float kSwellPower = 5.0;
    static const float kSwellGain = 24.0;
    static const float kShadeFloor = 0.3;
    static const float kShadeRange = 0.7;
    /// How much stronger than the material's the tint is.
    static const float kTintGain = 1.4;

    /// The swell: the world's value noise about 1 by the material's influence, none where the
    /// material keeps its noise in the object.
    static float swell(Interpolants i)
    {
        float3 drift = mat(Speed) * float3(mat(EnvDirX), mat(EnvDirY), mat(EnvDirZ));
        float3 at = worldPosition(i) * mat(NoiseScale) + drift * scene::time();
        float3 noise = float3(vertex::valueNoise(at), vertex::valueNoise(at * mat(NoiseScaleMultiplierY)),
                              vertex::valueNoise(at * mat(NoiseScaleMultiplierZ)));
        float weight = vertex::kInstanceNoiseWeight;
        float amount = (dot(noise, float3(weight, weight, weight)) - 1.0) * mat(NoiseBloatInfluence) + 1.0;
        return matOn(EnvStaticUseLocalPosition) ? 0.0 : amount;
    }

    public static Surface evaluate(Interpolants i)
    {
        float edge = clamp(powExp2(swell(i), kSwellPower) * kSwellGain, 0.0, 1.0);
        float held = sampleMap(water::bakedValueMap, WaterHeldMapUvs.held(i)).x;
        float glow = (mat(IGCLerpMin) + mat(FresnelPower) * powExp2(water::viewRim(i), water::kIgcSharpRimPower)) +
                     (mat(IGCLerpMax) - mat(IGCLerpMin)) * held;
        float depth = (mat(EnvDepthDistance2) - mat(EnvDepthDistance1)) * (1.0 - held) + mat(EnvDepthDistance1);
        float3 through = water::absorbed(depth * kNegLog2E, mat(WaterTranslucency).xyz * kTintGain);
        Surface s;
        s.albedo = water::dimmedScene(water::refracted(water::leanedUv(i)), (1.0 - edge) * kShadeRange + kShadeFloor, through);
        s.roughness = mat(Roughness);
        s.metal = gbuffer::encodeMetalOver(mat(Metalness), mat(IGCSpecularIntensity));
        s.ao = 1.0;
        s.normal = i.viewNormal();
        s.emission = glow * water::kIgcGlowScale * mat(EmissiveMultiplier);
        s.coverage = 1.0;
        s.alpha = 1.0;
        return s;
    }
};
