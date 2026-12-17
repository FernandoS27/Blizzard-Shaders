// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The charred glow's other scene programs (env::multMask's): the mask's alpha-tested
// variant, the glow without an emissive map (`_emissive_mult`), and the
// `_emissive_nomult` glow whose colour ramp runs along its own row.

#include "prelude.slangh"
__include "graphs/env/emissive/emissive";

/// `scene_def_gbuff_emissive_mult_mask_alphatest`: EnvSceneMultMask without a
/// metalness map, its alpha untested.
public struct EnvSceneMultMaskOpaque : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float darkening;
        Surface s = env::multMaskBare(i, darkening);
        s.ao = matOn(EnvStaticSimpleAO) ? s.ao : saturate(darkening * env::kDarkeningAoSlope + env::kDarkeningAoBase);
        return s;
    }
};

/// `scene_def_gbuff_emissive_mult`: the vertex colour's w is the glow's map, and
/// the albedo darkens to its own square, with no mask-1B occlusion term.
public struct EnvSceneMult : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        MultMaskUvs uv = MultMaskUvs(i);
        float edge = env::charredEdge(uv.objectPos, env::kCharPulseRate);
        float occlusion = sampleMap(ao, uv.maps).x;
        float m12 = sampleMap(env::emissiveMask2Map, uv.mask).x;
        float mask1b = (1.0 - m12) * mat(EnvEmissiveMask1BInfluence) + m12;
        float burn = saturate(mask1b * 2.0 * sampleMap(env::burnMap, uv.burn).x);
        float aoTerm = matOn(EnvStaticSimpleAO) ? 0.0 : (1.0 - occlusion) * 2.0 - 1.0;
        float3 n = unpackNormal(sampleMap(normal, uv.maps).xy);
        float down = 1.0 - viewToWorld(tangentToView(n, i)).z;
        float charred = mad(edge, toSigned(burn), aoTerm + edge) * 0.5 + 0.5;
        float spread = saturate(charred * powExp2(down, env::kCharDownPower));
        float glow = pow(spread, mat(CharredPower)) * i.color0().w;
        float darkening = downDarkening(down) * i.color0().w;

        float3 dark = sampleMap(albedo, uv.maps).rgb * darkening;
        float3 ramp = sampleMapWith(env::rampMap, gradientSampler, float2(glow, 0.0)).xyz;
        float3 color = saturate(lerp(dark * dark, mat(Color).xyz * ramp, glow) * mat(EnvAlbedoBrightness));

        float threshold = ditherThreshold(i.position().xy);
        glow = saturate(glow);
        glow = glow > kGlowFloor ? glow : (glow * kInvGlowFloor >= threshold ? kGlowFloor : 0.0);

        Surface s;
        s.albedo = helltideDesaturate(color);
        s.roughness = roughnessLerp(sampleMap(roughness, uv.maps).x, mat(EnvRoughnessLerp));
        s.metal = boostedMetal(sampleMap(metal, uv.maps).x);
        s.ao = matOn(EnvStaticSimpleAO) ? occlusion : saturate(darkening * env::kDarkeningAoSlope + env::kDarkeningAoBase);
        s.normal = n;
        s.emission = inverseExposure() * glow;
        s.coverage = i.color1().x >= threshold ? 1.0 : 0.0;
        s.alpha = 1.0;
        return s;
    }
};

/// `scene_def_gbuff_emissive_nomult`: the charred glow on its own sets, scaled by
/// EmissiveMultiplier; its colour ramp is read at ColorGradientV along a curve of
/// its own, and the occlusion follows the darkening alone.
/// The unmultiplied glow's sets: the object position on TEXCOORD7, metal and the
/// occlusion on 8, the albedo and the normal on 9, the burn and the second mask on 10,
/// the roughness on 11.xy.
struct NoMultUvs
{
    float3 objectPos;
    float2 metal, ao, albedo, normal, burn, mask, roughness;

    __init(Interpolants i)
    {
        objectPos = i.texcoord7().xyz;
        split(i.texcoord8(), metal, ao);
        split(i.texcoord9(), albedo, normal);
        split(i.texcoord10(), burn, mask);
        roughness = i.texcoord11().xy;
    }
};

public struct EnvSceneEmissiveNoMult : IGraph
{
    static const float kPulseRate = 1.5;
    /// The occlusion's share of the charring: 3 - 4 ao.
    static const float kAoCharScale = -4.0;
    static const float kAoCharBase = 3.0;
    /// The ramp's U from the charring.
    static const float kRampScale = 0.625;

    public static Surface evaluate(Interpolants i)
    {
        NoMultUvs uv = NoMultUvs(i);
        float edge = env::charredEdge(uv.objectPos, kPulseRate);
        float burn = saturate(sampleMap(env::emissiveMask2Map, uv.mask).x * 2.0 * sampleMap(env::burnMap, uv.burn).x);
        float aoTerm = sampleMap(ao, uv.ao).x * kAoCharScale + kAoCharBase;
        float3 n = unpackNormal(sampleMap(normal, uv.normal).xy);
        float down = 1.0 - viewToWorld(tangentToView(n, i)).z;
        float charred = (aoTerm + edge) + edge * toSigned(burn);
        float slope = powExp2(down, env::kCharDownPower);
        float glow = saturate(slope * (charred * 0.5 + 0.5));

        float2 at = float2((charred * kRampScale + kRampScale) * saturate(slope), mat(ColorGradientV));
        float3 ramp = sampleMapWith(env::rampMap, gradientSampler, at).xyz;
        float3 color = saturate(lerp(sampleMap(albedo, uv.albedo).rgb, mat(Color).xyz * ramp, glow) *
                                mat(EnvAlbedoBrightness));

        float threshold = ditherThreshold(i.position().xy);
        float emission = mat(EmissiveMultiplier) * glow;
        emission = emission > kGlowFloor ? emission : (emission * kInvGlowFloor >= threshold ? kGlowFloor : 0.0);

        Surface s;
        s.albedo = helltideDesaturate(color);
        s.roughness = roughnessLerp(sampleMap(roughness, uv.roughness).x, mat(EnvRoughnessLerp));
        s.metal = boostedMetal(sampleMap(metal, uv.metal).x);
        s.ao = saturate(downDarkening(down) * env::kDarkeningAoSlope + env::kDarkeningAoBase);
        s.normal = n;
        s.emission = inverseExposure() * emission;
        s.coverage = ditherVisible(i, threshold);
        s.alpha = 1.0;
        return s;
    }
};
