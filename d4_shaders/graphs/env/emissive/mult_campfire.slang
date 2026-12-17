// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// More of `scene_opaque_emissive_mult_pbr`'s kin: plain maps on four UV sets and
// a glow tinting the albedo through a colour ramp.

#include "prelude.slangh"
__include "graphs/env/emissive/emissive";
__include "graphs/env/emissive/mult_pbr";

/// `prop_opaque_emissive_mult_pbr`: the scene's, with the second mask and the
/// normal map's sets swapped, and the props' hit flash.
public struct EnvPropEmissiveMultPbr : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        CharredPbrUvs uv = CharredPbrUvs.prop(i);
        float glow = saturate(sampleMap(env::emissiveMask2Map, uv.mask).x * 2.0 * sampleMap(env::burnMap, uv.burn).x) *
                     mat(EmissiveMultiplier) * sampleMap(emissiveMaskMap, uv.emissive).x;
        float3 ramp = sampleMapWith(env::rampMap, gradientSampler, float2(saturate(glow), 0.0)).xyz;

        Surface s;
        s.albedo = lerp(sampleMap(albedo, uv.albedo).xyz, mat(EmissiveColor).xyz * ramp, mat(EmissiveColorLerp) * saturate(glow));
        s.roughness = sampleMap(roughness, uv.roughness).x;
        s.metal = sampleMap(metal, uv.metal).x;
        s.ao = sampleMap(ao, uv.ao).x;
        s.normal = unpackNormal(sampleMap(normal, uv.normal).xy);
        s.emission = glow;
        s.coverage = ditherVisible(i, ditherThreshold(i.position().xy));
        s.alpha = 1.0;
        env::propHitFlashOn(s, i);
        return s;
    }
};

/// `scene_def_gbuff_emissive_mult_campfire`: embers that glow from below, by how
/// far the world normal points down, within a pulsing sphere around the
/// object's fire (TEXCOORD7) and the masks; the occlusion is the glow's.
/// The campfire's sets: the fire's object position on TEXCOORD7, then metal and the
/// occlusion, the albedo and the normal, the burn and the second mask, the glow and
/// the roughness.
struct CampfireUvs
{
    float3 objectPos;
    float2 metal, ao, albedo, normal, burn, mask, emissive, roughness;

    __init(Interpolants i)
    {
        objectPos = i.texcoord7().xyz;
        split(i.texcoord8(), metal, ao);
        split(i.texcoord9(), albedo, normal);
        split(i.texcoord10(), burn, mask);
        split(i.texcoord11(), emissive, roughness);
    }
};

public struct EnvSceneEmissiveMultCampfire : IGraph
{
    static const float kPulseRate = 1.5;
    /// The fire's sphere: the object position scaled, its centre a quarter down.
    static const float kSphereScale = 3.0;
    static const float kSphereDrop = -0.25;
    static const float kEmberBias = asfloat(0xBF4CCCCCu);
    static const float kUnderPower = 3.0;
    static const float kHotScale = 1.5;
    static const float kHotPower = 5.0;
    static const float kRampScale = 1.25;

    public static Surface evaluate(Interpolants i)
    {
        CampfireUvs uv = CampfireUvs(i);
        float pulse = cos(scene::time() * kPulseRate) * env::kCharPulseDepth + env::kCharPulseMean;
        float3 p = uv.objectPos * kSphereScale * pulse;
        float mask = sampleMap(env::emissiveMask2Map, uv.mask).x * 2.0 * sampleMap(env::burnMap, uv.burn).x;
        float q = kSphereDrop - p.z;
        float sphere = saturate(sqrt(p.x * p.x + p.y * p.y + q * q));
        float embers = (1.0 - sampleMap(ao, uv.ao).x) + sampleMap(emissiveMaskMap, uv.emissive).x;
        float3 n = unpackNormal(sampleMap(normal, uv.normal).xy);
        float down = 1.0 - viewToWorld(tangentToView(n, i)).z;
        float spread = (embers + (1.0 - sphere) * saturate(mask)) * 2.0 + (kEmberBias - sphere);
        spread = spread * 0.5 + 0.5;
        float under = pow(down, kUnderPower);
        float hot = saturate(pow(down * kHotScale, kHotPower));
        float3 ramp = sampleMapWith(env::rampMap, gradientSampler, float2(saturate(under) * kRampScale * spread, mat(ColorGradientV))).xyz;
        float3 base = sampleMap(albedo, uv.albedo).xyz;
        float glow = saturate(spread * under);
        float3 lit = (base * (mat(Color).xyz * ramp - hot) + base) * hot;

        Surface s;
        s.albedo = lerp(lit, ramp, glow);
        s.roughness = sampleMap(roughness, uv.roughness).x;
        s.metal = sampleMap(metal, uv.metal).x;
        s.ao = saturate(hot * env::kDarkeningAoSlope + env::kDarkeningAoBase);
        s.normal = n;
        s.emission = glow * mat(EmissiveMultiplier);
        s.coverage = ditherVisible(i, ditherThreshold(i.position().xy));
        s.alpha = 1.0;
        return s;
    }
};

/// `prop_def_gbuff_emissive_mult_mask_alphaTest_doublesided`: env::multMask as it
/// is, no hit flash; the albedo's alpha tested.
public struct EnvPropMultMaskTwoSided : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float darkening;
        return env::multMask(i, darkening);
    }
};
