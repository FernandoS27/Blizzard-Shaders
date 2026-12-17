// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The mounts' VFX layer without the dithered blur (`mount_opaque_vfxLayer`): the layer's
// alpha tested, its emission as the heroes' (graphs/actor/mount/vfx.slang has the blur's);
// and `mount_opaque_vfxLayer_dithered`: the mount's own emission, the layer colouring the
// albedo and its alpha dithered against the blue noise.

#include "prelude.slangh"

/// The layer's alpha: its noises lifted to white and contrasted, leaning to @p emNoise by the
/// fresnel influence, over the albedo's under the shape.
float mountVfxLayerAlpha(float albedoAlpha, float mask, float emNoise, float noise1, float noise2)
{
    float alpha1 = mat(Noise1AlphaMultiply) * noise1, alpha2 = mat(Noise2AlphaMultiply) * noise2;
    float white = max(mat(Noise1AlphaLerpToWhite) * (1.0 - alpha1) + alpha1,
                      mat(Noise2AlphaLerpToWhite) * (1.0 - alpha2) + alpha2);
    float noise = saturate((white - 0.5) * (mat(AlphaContrast) + 1.0) + 0.5);
    float layer = (emNoise - noise) * mat(FresnelAlphaInfluence) + noise;
    float base = mat(ChrVfxLayerAlphaLerp) * (albedoAlpha - 1.0) + 1.0;
    return (layer - base) * mask + base;
}

/// Whether the layer's emission noise is weighed by the vertex fresnel (lifted toward white).
public interface IMountVfxFresnel
{
    static float apply(float emNoise, Interpolants i);
}

public struct MountVfxFresnelOff : IMountVfxFresnel
{
    public static float apply(float emNoise, Interpolants i) { return emNoise; }
};

struct MountVfxFresnel20Uvs
{
    float fresnel;
    [ForceInline] __init(Interpolants i) { fresnel = i.texcoord20().x; }
};

/// Permutation 12: the fresnel in TEXCOORD20's x.
public struct MountVfxFresnel20 : IMountVfxFresnel
{
    public static float apply(float emNoise, Interpolants i)
    {
        MountVfxFresnel20Uvs uv = MountVfxFresnel20Uvs(i);
        return emNoise * (mat(FresnelLerpToWhite) * (1.0 - uv.fresnel) + uv.fresnel);
    }
};

struct MountVfxLayerTestedUvs
{
    float vertexMask;
    float2 metal, ao, albedo, normal, detail1, detail2, detail3, dyeMask;
    [ForceInline] __init(Interpolants i)
    {
        vertexMask = i.texcoord11().z;
        split(i.texcoord12(), metal, ao);
        split(i.texcoord13(), albedo, normal);
        split(i.texcoord14(), detail1, detail2);
        split(i.texcoord16(), detail3, dyeMask);
    }
};

/// Laid out as MountVfxLayer; the layer's alpha tested and no vertex fresnel.
public struct MountVfxLayerTested : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        MountVfxLayerTestedUvs uv = MountVfxLayerTestedUvs(i);
        actor::Pixel px = actor::Pixel(i);
        float vertexMask = uv.vertexMask;

        actor::DetailSets sets = actor::DetailSets(uv.dyeMask, uv.detail1, uv.detail2, uv.detail3);

        // Normal: the base map, then each detail set's map laid over it.
        float3 n = sets.laidStepwise(unpackNormal(sampleMap(normal, uv.normal).xy));

        float3 viewNormal = mul(n, px.tbn);

        float ao = sampleMap(ao, uv.ao).x;
        float height = actor::boundsHeight(px.objectPos);

        HeroVfxLayerNode layer = HeroVfxLayerNode.make(px.uv0, px.objectPos);

        // The dye: as the hero's.
        float4 albedoTex = sampleMap(albedo, uv.albedo);
        float3 albedoMap = albedoTex.xyz;
        actor::Dye dye = actor::Dye(px.uv0.xy, sets.mask, albedoMap, sampleMap(roughness, px.uv0.xy).x);
        float metalness = matOn(UsesDyeOpacityPackedTexture) ? dye.tex.z : sampleMap(metal, uv.metal).x;

        // Emission: the emissive mask's, toward the layer's noise through its map.
        float emMask = sampleMap(emissiveMaskMap, mat(ZSwitchUVsetsEmissive) == UvSet.Second ? px.uv0.zw :
                                 px.uv0.xy).x * mat(ChrVfxLayerEmissiveTextureMultiplier);
        float layerEm = (mat(ChrVfxLayerEmissiveMultiplier) * layer.emNoise) * layer.emissiveMap();

        // The override colour on the rim, before the vertex colour and the wetness.
        float glow = actor::rimGlow(normalize(viewNormal), height);
        float4 overrideColor = actor::overrideColor();
        float3 base = dye.over(albedoMap);
        float3 color = lerp(base, layer.color, layer.colorWeight);
        color = lerp(color, overrideColor.xyz, overrideColor.w * glow);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        color = actor::vertexColorTinted(color, i) * wet.darkening(metalness);

        // Frost: as the hero's, an ice tint and normal.
        actor::Frost frost = actor::Frost(actor::surfaceState().y *
                                          actor::frostCover(vertexMask, ao, px.objectPos, px.uv0.xy));
        float3 nFrost = frost.normal(n, px.objectPos);
        color = frost.albedo(color);
        float3 highlight = actor::highlight(px.gDotV);

        // Dead: darker over the darkening's duration, unless held off (row 59's x).
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::bloodiness());
        float roughDetail = sets.roughnessMount(dye.roughness);

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = frost.roughness(roughDetail * wet.smoothing(metalness));
        s.metal = frost.metal(metalness);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = mul(nFrost, px.tbn);
        s.emission = actor::emitted(highlight, (emMask + glow) + (layerEm - emMask) * layer.emWeight);
        s.visible = fadeKept(i);
        s.alpha = mountVfxLayerAlpha(albedoTex.w, layer.mask, layer.emNoise, layer.noise1, layer.noise2);
        return s;
    }
};

struct MountVfxLayerDitheredUvs
{
    float vertexMask;
    float2 metal, albedo, normal, emissive, emissiveColor, ao, detail1, detail2, dyeMask, detail3;
    [ForceInline] __init(Interpolants i)
    {
        vertexMask = i.texcoord11().z;
        split(i.texcoord12(), metal, albedo);
        normal = i.texcoord13().xy;
        emissive = i.texcoord14().zw;
        emissiveColor = i.texcoord15().zw;
        split(i.texcoord16(), ao, detail1);
        split(i.texcoord17(), detail2, dyeMask);
        detail3 = i.texcoord18().xy;
    }
};

/// Metal and albedo in TEXCOORD12, the normal in 13's xy, the emissive map in 14's zw, the
/// emissive colour map's UV in 15's zw; AO in 16's xy, detail set 1 in 16's zw, set 2 and
/// the dye mask in 17, set 3 in 18's xy. No exposure: the emission is the emissive term.
public struct MountVfxLayerDithered<F : IMountVfxFresnel> : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        MountVfxLayerDitheredUvs uv = MountVfxLayerDitheredUvs(i);
        actor::Pixel px = actor::Pixel(i);
        float vertexMask = uv.vertexMask;

        actor::DetailSets sets = actor::DetailSets(uv.dyeMask, uv.detail1, uv.detail2, uv.detail3);

        // Normal: the base map, then each detail set's map laid over it.
        float3 n = sets.laidStepwise(unpackNormal(sampleMap(normal, uv.normal).xy));

        float3 viewNormal = mul(n, px.tbn);

        float ao = sampleMap(ao, uv.ao).x;
        float height = actor::boundsHeight(px.objectPos);

        HeroVfxLayerNode layer = HeroVfxLayerNode.make(px.uv0, px.objectPos);

        // The dye: as the hero's.
        float4 albedoTex = sampleMap(albedo, uv.albedo);
        float3 albedoMap = albedoTex.xyz;
        actor::Dye dye = actor::Dye(px.uv0.xy, sets.mask, albedoMap, sampleMap(roughness, px.uv0.xy).x);
        float metalness = matOn(UsesDyeOpacityPackedTexture) ? dye.tex.z : sampleMap(metal, uv.metal).x;

        // Emission: the mask and the fresnel-weighted map; the colour laid under the layer's.
        float mask = sampleMap(emissiveMaskMap, mat(ZSwitchUVsetsEmissive) == UvSet.Second ? px.uv0.zw : px.uv0.xy).x;
        float emMap = actor::emissiveMap(uv.emissive, px.gDotV);
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = mat(EmissiveColorSource) == ColorSource.Texture ?
                         HeroEmissiveMapped.color(uv.emissiveColor, px.objectPos, i) : mat(EmissiveColor).xyz;

        // The override colour on the rim, before the vertex colour and the wetness.
        float4 overrideColor = actor::overrideColor();
        float overrideWeight = actor::rimOverrideWeight(actor::rimShape(normalize(viewNormal), height), height);
        float3 base = dye.over(albedoMap);
        float3 color = lerp(lerp(base, emColor, emLerp), layer.color, layer.colorWeight);
        color = lerp(color, overrideColor.xyz, overrideWeight);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        color = actor::vertexColorTinted(color, i) * wet.darkening(metalness);

        // Frost: as the hero's, an ice tint and normal.
        actor::Frost frost = actor::Frost(actor::surfaceState().y *
                                          actor::frostCover(vertexMask, ao, px.objectPos, px.uv0.xy));
        float3 nFrost = frost.normal(n, px.objectPos);
        color = frost.albedo(color);
        float3 highlight = actor::highlight(px.gDotV);

        // Dead: darker over the darkening's duration, unless held off (row 59's x).
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::bloodiness());
        float roughDetail = sets.roughnessMount(dye.roughness);

        // The blue noise's step this frame, which the fade and the layer's alpha both dither by.
        float dither = ditherNoise(i.position().xy);
        float alpha = mountVfxLayerAlpha(albedoTex.w, layer.mask, F.apply(layer.emNoise, i), layer.noise1,
                                         layer.noise2);

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = frost.roughness(roughDetail * wet.smoothing(metalness));
        s.metal = frost.metal(metalness);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = mul(nFrost, px.tbn);
        s.emission = HeroEmissiveMapped.term(mask, emMap, float2(0.0, 0.0));
        s.visible = i.color1().x >= dither * kDitherVisibleRange + kDitherVisibleFloor;
        s.alpha = alpha > mat(NoiseOffset) + dither * mat(NoiseScale) ? 1.0 : 0.0;
        return s;
    }
};
