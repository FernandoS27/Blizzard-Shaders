// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The malignant boss's tubes (`boss_malignantTube_vertanim_opaque` and its alpha test):
// the vampire's tint layer, the emissive map coloured through a gradient and broken by
// a noise; no rim glow or override colour.

#include "prelude.slangh"

/// Metal and albedo in TEXCOORD11, the normal in 12's zw, the translucency in 14's zw,
/// the emissive map and its noise in 15, the subsurface mask in 18's zw, AO in 19's xy.
public struct MalignantTubeLayout : IMonsterLayout
{
    public static MonsterUvs uvs(Interpolants i)
    {
        MonsterUvs u = (MonsterUvs)0;
        split(i.texcoord11(), u.maps.metal, u.maps.albedo);
        u.maps.normal = i.texcoord12().zw;
        u.translucency = i.texcoord14().zw;
        u.maps.emissive = i.texcoord15().xy;
        u.subsurface = i.texcoord18().zw;
        u.maps.ao = i.texcoord19().xy;
        return u;
    }
};

struct MalignantTubePixelUvs
{
    float2 layer, tubeNoise, layerSecond, tint, tintSecond, emissiveMask, mask, maskSecond, roughness;
    [ForceInline] __init(Interpolants i)
    {
        split(i.texcoord15(), layer, tubeNoise);
        split(i.texcoord16(), layerSecond, tint);
        tintSecond = i.texcoord17().zw;
        emissiveMask = i.texcoord19().zw;
        mask = i.texcoord19().zw;
        split(i.texcoord20(), maskSecond, roughness);
    }
};

public struct MalignantTube : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        MalignantTubePixelUvs uvs = MalignantTubePixelUvs(i);
        MonsterUvs uv = MalignantTubeLayout.uvs(i);
        actor::Pixel px = actor::Pixel(i);

        float3 n = unpackNormal(sampleMap(normal, uv.maps.normal).xy);
        float3 viewNormal = mul(n, px.tbn);

        // Where the albedo takes the tint colour: the tint map, or the masked second layer.
        float2 uvTint = mat(ZSwitchUVsetsColor1) == UvSet.Second ? uvs.tintSecond : uvs.tint;
        float2 uvLayer = mat(ZSwitchUVsetsEmissive1) == UvSet.Second ? uvs.layerSecond : uvs.layer;
        float2 uvMask = mat(ZSwitchUVsetsEmissive) == UvSet.Second ? uvs.maskSecond : uvs.mask;
        float tintMap = saturate(sampleMapWith(actor::colorTintMap, dissolveSampler, uvTint).x * mat(ColorTintIntensity));
        float mask = sampleMapWith(emissiveMaskMap, dissolveSampler, uvMask).x;
        float tint = (max(tintMap, mask * sampleMapWith(actor::tintLayerMap, dissolveSampler, uvLayer).x) * mask) * mat(EmissiveToAlbedoLerp);

        // The emissive map, its fresnel flipped where the material asks, through the gradient.
        float emFresnel = actor::fresnel(px.gDotV, mat(FresnelDoubleSided), mat(FresnelPowerEmissive),
                                         mat(FresnelSlopeEmissive));
        float emMap = sampleMap(actor::emissiveTextureMap, uv.maps.emissive).x *
                      invertBy(emFresnel, asSwitch(mat(FresnelInverseEmissive)));
        float3 gradient = sampleMap(actor::tubeGradientMap, float2(saturate(emMap), mat(ColorGradientV))).xyz;
        float noise = sampleMapWith(actor::tubeNoiseMap, dissolveSampler, uvs.tubeNoise).x;
        float emLerp = saturate(mat(EmissiveGradientMultiplier) * emMap) * noise;

        actor::Blood blood = px.blood();
        actor::HitFlash hit = px.hit(viewNormal);
        float metalMap = sampleMap(metal, uv.maps.metal).x;
        float metalness = metalMap - metalMap * blood.cover;

        float3 color = lerp(sampleMap(albedo, uv.maps.albedo).xyz, mat(ColorTint).xyz, tint);
        color = lerp(color, gradient * mat(EmissiveColor).xyz, emLerp);
        color = blood.albedo(color);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Monster);
        color = hit.over(color) * wet.darkening(metalness);
        float3 highlight = actor::highlight(px.gDotV);
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::deathDarkenHeld());
        float glow = sampleMapWith(emissiveMaskMap, dissolveSampler, uvs.emissiveMask).x + (noise * emMap) * mat(EmissiveMultiplier);

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = blood.roughness(max(sampleMap(roughness, uvs.roughness).x, tint)) *
                      wet.smoothing(metalness);
        s.metal = boostedMetal(metalness);
        s.ao = sampleMap(ao, uv.maps.ao).x * mat(AOMultiplier);
        s.viewNormal = viewNormal;
        s.emission = actor::emitted(highlight, blood.emissionScale() * glow + hit.emission());
        s.visible = fadeKept(i);
        s.alpha = sampleMap(albedo, uv.maps.albedo).w;
        return s;
    }
};
