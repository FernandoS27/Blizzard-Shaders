// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The mounts' VFX layer (`mount_opaque_vfxLayer_ditherBlur`): the mount's surface, its
// emission and emissive colour replaced by the heroes' VFX layer (graphs/actor/hero/vfx.slang),
// the layer's emission weighed by the vertex fresnel.

#include "prelude.slangh"

struct MountVfxLayerUvs
{
    float vertexMask, fresnel;
    float2 metal, ao, albedo, normal, detail1, detail2, detail3, dyeMask;
    [ForceInline] __init(Interpolants i)
    {
        vertexMask = i.texcoord11().z;
        split(i.texcoord12(), metal, ao);
        split(i.texcoord13(), albedo, normal);
        split(i.texcoord14(), detail1, detail2);
        split(i.texcoord16(), detail3, dyeMask);
        fresnel = i.texcoord19().x;
    }
};

/// Metal and AO in TEXCOORD12, albedo and the normal in 13, detail sets 1 and 2 in 14, set 3
/// and the dye mask in 16; the vertex fresnel in 19's x.
public struct MountVfxLayer<O : IMountOpacity> : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        MountVfxLayerUvs uv = MountVfxLayerUvs(i);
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
        float3 albedoMap = sampleMap(albedo, uv.albedo).xyz;
        actor::Dye dye = actor::Dye(px.uv0.xy, sets.mask, albedoMap, sampleMap(roughness, px.uv0.xy).x);
        float metalness = matOn(UsesDyeOpacityPackedTexture) ? dye.tex.z : sampleMap(metal, uv.metal).x;

        // Emission: the emissive mask's, toward the layer's noise through its map, the noise
        // leant to the vertex fresnel (lifted toward white) by its influence.
        float emMask = sampleMap(emissiveMaskMap, mat(ZSwitchUVsetsEmissive) == UvSet.Second ? px.uv0.zw :
                                 px.uv0.xy).x * mat(ChrVfxLayerEmissiveTextureMultiplier);
        float fresnel = mat(FresnelLerpToWhite) * (1.0 - uv.fresnel) + uv.fresnel;
        float noise = mat(FresnelEmissiveInfluence) * (layer.emNoise * fresnel - layer.emNoise) + layer.emNoise;
        float layerEm = (layer.emissiveMap() * mat(ChrVfxLayerEmissiveMultiplier)) * noise;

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
        s.alpha = O.alpha(0.0, i);
        return s;
    }
};
