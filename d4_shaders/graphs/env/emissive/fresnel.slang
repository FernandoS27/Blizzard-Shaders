// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_basic_to_emissive_mult_mask_skinned`: the world-dyed
// surface lerped toward a second albedo (tex13, by ColorLerp and tex14), then
// toward the emissive colour by the actors' fresnel-weighted map (tex201) and
// a burn mask read along a gradient (emissiveMaskMap at tex201's value). Only the
// fresnel part glows; nothing is dithered out.

#include "prelude.slangh"

/// The skinned glow's sets: the albedo and the edge on TEXCOORD7, the occlusion's
/// second and third on 8, the burn and the second mask on 9, the dye's mask and the
/// colour lerp's mask on 10.
struct SkinnedGlowUvs
{
    env::Uvs maps;
    float2 edge, burn, mask, lerpMask;

    __init(Interpolants i)
    {
        split(i.texcoord7(), maps.albedo, edge);
        split(i.texcoord8(), maps.aoSecond, maps.aoThird);
        split(i.texcoord9(), burn, mask);
        split(i.texcoord10(), maps.dyeMask, lerpMask);
    }
};

public struct EnvSceneToEmissiveSkinned : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        SkinnedGlowUvs at = SkinnedGlowUvs(i);
        float4 base = sampleMap(albedo, at.maps.albedo);
        float3 color = env::dyedAlbedo(base.rgb, at.maps.dyeMask, i);

        float nDotV = dot(normalize(normalize(-i.viewPosition())), normalize(i.viewNormal()));
        float fresnel = actor::fresnel(nDotV, mat(FresnelDoubleSided), mat(FresnelPowerEmissive), mat(FresnelSlopeEmissive));
        fresnel = invertBy(fresnel, asSwitch(mat(FresnelInverseEmissive)));
        float m12 = sampleMap(env::emissiveMask2Map, at.mask).x;
        float mask1b = (1.0 - m12) * mat(EnvEmissiveMask1BInfluence) + m12;
        float burn = saturate(mask1b * 2.0 * sampleMap(env::burnMap, at.burn).x);
        float3 burnColor = sampleMap(emissiveMaskMap, sampleMap(env::skinEdgeMap, at.maps.albedo).xx).rgb * burn;
        float edge = sampleMap(env::skinEdgeMap, at.edge).x * fresnel;
        float emLerp = mat(EmissiveColorLerp) * burnColor.x + edge;
        float3 emColor = mat(EmissiveColorSource) == ColorSource.Texture ? burnColor : mat(EmissiveColor).xyz;

        color = lerp(color, sampleMap(env::colorLerpMap, at.maps.albedo).rgb,
                     saturate(mat(ColorLerp) * 2.0 - 1.0 + sampleMap(env::colorLerpMaskMap, at.lerpMask).x));
        color = saturate(mat(EnvAlbedoBrightness) * lerp(color, emColor, emLerp));
        float glow = mat(EmissiveTextureMultiplier) * edge * mat(EmissiveMultiplier);
        glow = min(max(glow, 0.0), glow);
        float threshold = ditherThreshold(i.position().xy);
        glow = ditheredGlow(glow, threshold);
        float2 uv = at.maps.standard();

        Surface s;
        s.albedo = helltideDesaturate(color);
        s.roughness = roughnessLerp(sampleMap(roughness, uv).x, mat(EnvRoughnessLerp));
        s.metal = boostedMetal(sampleMap(metal, uv).x);
        s.ao = sampleMap(ao, at.maps.occlusion(uv)).x;
        s.normal = unpackNormal(sampleMap(normal, uv).xy);
        s.emission = inverseExposure() * glow;
        s.coverage = 1.0;
        s.alpha = 1.0;
        return s;
    }
};
