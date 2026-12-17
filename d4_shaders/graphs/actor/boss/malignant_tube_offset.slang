// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The malignant tubes (`malignant_tube_vertex_offset_opaque_pbr`): a glow from the
// emissive map, brighter at the rim and masked twice, picks its colour off a gradient
// and fades the tinted albedo into it; the emission scaled between night and day.

#include "prelude.slangh"

/// The rim's fresnel power.
static const float kTubeRimPower = 5.0;

struct MalignantTubeOffsetUvs
{
    float2 mask, emissiveTexture, base;
    float glow;
    [ForceInline] __init(Interpolants i)
    {
        mask = i.texcoord13().zw;
        emissiveTexture = i.texcoord14().xy;
        base = i.texcoord16().xy;
        glow = i.texcoord16().z;
    }
};

/// Every map on TEXCOORD16's xy, the glow's strength in its z; the emissive map in 14,
/// its masks (texture 86, on their own sampler) in 13's zw.
public struct MalignantTubeOffset : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        MalignantTubeOffsetUvs uvs = MalignantTubeOffsetUvs(i);
        actor::Pixel px = actor::Pixel(i);
        float2 uv = uvs.base;
        float2 maskUv = uvs.mask;

        float3 n = unpackNormal(sampleMap(normal, uv).xy);
        float3 viewNormal = mul(n, px.tbn);

        // The glow: the fresnel-weighted map, toward the rim's own by the fresnel strength,
        // through the two masks.
        float emTex = sampleMap(actor::emissiveTextureMap, uvs.emissiveTexture).x;
        float emFresnel = actor::fresnel(px.gDotV, mat(FresnelDoubleSided), mat(FresnelPowerEmissive),
                                         mat(FresnelSlopeEmissive));
        float emMap = emTex * invertBy(emFresnel, asSwitch(mat(FresnelInverseEmissive)));
        float rim = actor::fresnel(px.gDotV, mat(FresnelDoubleSided), kTubeRimPower, 2.0);
        float lit = lerp(emMap, max((rim * 0.5) * emTex, emMap), saturate(mat(FresnelStrength)));
        float masks = sampleMapWith(emissiveMaskMap, emissiveMaskSampler, maskUv).x *
                      sampleMapWith(emissiveMaskMap, emissiveMaskSampler, maskUv * 2.0).x;
        float glow = mad(masks, lit, emMap) * uvs.glow;

        float3 gradient = sampleMap(actor::tubeGradientMap, float2(saturate(glow), mat(ColorGradientV))).xyz;
        float3 color = lerp(sampleMap(albedo, uv).xyz * mat(ColorTintIntensity), gradient * mat(EmissiveColor).xyz,
                            saturate(mat(EmissiveGradientMultiplier) * glow));

        actor::Blood blood = px.blood();
        color = blood.albedo(color);
        actor::HitFlash hit = px.hit(viewNormal);
        float metalMap = sampleMap(metal, uv).x;
        float metalness = metalMap - metalMap * blood.cover;

        actor::Wetness wet = actor::Wetness(actor::WetResponse.Monster);
        color = hit.over(color) * wet.darkening(metalness);
        float3 highlight = actor::highlight(px.gDotV);
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::deathDarkenHeld());
        // Row 54's x, which leans the hit flash, here leans night to day.
        float dayNight = dayNightEmissive();

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = blood.roughness(sampleMap(roughness, uv).x) * wet.smoothing(metalness);
        s.metal = boostedMetal(metalness);
        s.ao = sampleMap(ao, uv).x * mat(AOMultiplier);
        s.viewNormal = viewNormal;
        s.emission =
            (actor::emitted(highlight, (mat(EmissiveMultiplier) * glow) * blood.emissionScale() + hit.emission())) *
                     dayNight;
        s.visible = fadeKept(i);
        s.alpha = mat(AlphaMul) * sampleMap(albedo, uv).w;
        return s;
    }
};
