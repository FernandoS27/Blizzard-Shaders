// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The mounts' VFX layer without the dithered blur (`mount_opaque_vfxLayer`): the layer's
// alpha tested, its emission as the heroes' (graphs/actor_mount_vfx.slang has the blur's);
// and `mount_opaque_vfxLayer_dithered`: the mount's own emission, the layer colouring the
// albedo and its alpha dithered against the blue noise.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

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

/// Permutation 12: the fresnel in TEXCOORD20's x.
public struct MountVfxFresnel20 : IMountVfxFresnel
{
    public static float apply(float emNoise, Interpolants i)
    {
        return emNoise * (mat(FresnelLerpToWhite) * (1.0 - i.texcoord20().x) + i.texcoord20().x);
    }
};

/// Laid out as MountVfxLayer; the layer's alpha tested and no vertex fresnel.
public struct MountVfxLayerTested : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 objectPos = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float4 uvA = float4(i.texcoord12().xy, i.texcoord13().xy), uvB = float4(i.texcoord12().zw, i.texcoord13().zw);
        float4 uvC = i.texcoord14(), uvD = i.texcoord16();
        float vertexMask = i.texcoord11().z;

        actor::DetailSets sets = actor::DetailSets(uvD.zw, uvC.xy, uvC.zw, uvD.xy);

        // Normal: the base map, then each detail set's map laid over it.
        float3 n = sets.laidStepwise(unpackNormal(sampleMap(normal, uvB.zw).xy));

        float3x3 tbn = i.tangentFrame();
        float3 viewNormal = mul(n, tbn);

        float ao = sampleMap(ao, uvB.xy).x;
        float3 viewDir = normalize(-viewPos);
        float3 viewVec = normalize(viewDir);
        float gDotV = dot(viewVec, normalize(geomNormal));
        float height = actor::boundsHeight(objectPos);

        HeroVfxLayerNode layer = HeroVfxLayerNode.make(uv0, objectPos);

        // The dye: as the hero's.
        float4 albedoTex = sampleMap(albedo, uvA.zw);
        float3 albedoMap = albedoTex.xyz;
        actor::Dye dye = actor::Dye(uv0.xy, sets.mask, albedoMap, sampleMap(roughness, uv0.xy).x);
        float metalness = mat(UsesDyeOpacityPackedTexture) > 0.5 ? dye.tex.z : sampleMap(metal, uvA.xy).x;

        // Emission: the emissive mask's, toward the layer's noise through its map.
        float emMask = sampleMap(tex86, mat(ZSwitchUVsetsEmissive) == UvSet.Second ? uv0.zw : uv0.xy).x *
                       mat(ChrVfxLayerEmissiveTextureMultiplier);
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
        actor::Frost frost = actor::Frost(actor::surfaceState().y * actor::frostCover(vertexMask, ao, objectPos, uv0.xy));
        float3 nFrost = frost.normal(n, objectPos);
        color = frost.albedo(color);
        float3 highlight = actor::highlight(gDotV);

        // Dead: darker over the darkening's duration, unless held off (row 59's x).
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::bloodiness());
        float roughDetail = sets.roughnessMount(dye.roughness);

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = frost.roughness(roughDetail * wet.smoothing(metalness));
        s.metal = frost.metal(metalness);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = mul(nFrost, tbn);
        s.emission = mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (emMask + glow) + (layerEm - emMask) * layer.emWeight) /
                     readExposure(tex151, exposureSampler);
        s.visible = fadeKept(i);
        s.alpha = mountVfxLayerAlpha(albedoTex.w, layer.mask, layer.emNoise, layer.noise1, layer.noise2);
        return s;
    }
};

/// Metal and albedo in TEXCOORD12, the normal in 13's xy, the emissive map in 14's zw, the
/// emissive colour map's UV in 15's zw; AO in 16's xy, detail set 1 in 16's zw, set 2 and
/// the dye mask in 17, set 3 in 18's xy. No exposure: the emission is the emissive term.
public struct MountVfxLayerDithered<F : IMountVfxFresnel> : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 objectPos = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float4 uvA = i.texcoord12();
        float4 uvC = float4(i.texcoord16().zw, i.texcoord17().xy), uvD = float4(i.texcoord18().xy, i.texcoord17().zw);
        float vertexMask = i.texcoord11().z;

        actor::DetailSets sets = actor::DetailSets(uvD.zw, uvC.xy, uvC.zw, uvD.xy);

        // Normal: the base map, then each detail set's map laid over it.
        float3 n = sets.laidStepwise(unpackNormal(sampleMap(normal, i.texcoord13().xy).xy));

        float3x3 tbn = i.tangentFrame();
        float3 viewNormal = mul(n, tbn);

        float ao = sampleMap(ao, i.texcoord16().xy).x;
        float3 viewDir = normalize(-viewPos);
        float3 viewVec = normalize(viewDir);
        float gDotV = dot(viewVec, normalize(geomNormal));
        float height = actor::boundsHeight(objectPos);

        HeroVfxLayerNode layer = HeroVfxLayerNode.make(uv0, objectPos);

        // The dye: as the hero's.
        float4 albedoTex = sampleMap(albedo, uvA.zw);
        float3 albedoMap = albedoTex.xyz;
        actor::Dye dye = actor::Dye(uv0.xy, sets.mask, albedoMap, sampleMap(roughness, uv0.xy).x);
        float metalness = mat(UsesDyeOpacityPackedTexture) > 0.5 ? dye.tex.z : sampleMap(metal, uvA.xy).x;

        // Emission: the mask and the fresnel-weighted map; the colour laid under the layer's.
        float mask = sampleMap(tex86, mat(ZSwitchUVsetsEmissive) == UvSet.Second ? uv0.zw : uv0.xy).x;
        float emMap = actor::emissiveMap(i.texcoord14().zw, gDotV);
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = mat(EmissiveColorSource) == ColorSource.Texture ? HeroEmissiveMapped.color(i.texcoord15().zw, objectPos, i)
                                                         : mat(EmissiveColor).xyz;

        // The override colour on the rim, before the vertex colour and the wetness.
        float4 overrideColor = actor::overrideColor();
        float overrideWeight = actor::rimOverrideWeight(actor::rimShape(normalize(viewNormal), height), height);
        float3 base = dye.over(albedoMap);
        float3 color = lerp(lerp(base, emColor, emLerp), layer.color, layer.colorWeight);
        color = lerp(color, overrideColor.xyz, overrideWeight);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        color = actor::vertexColorTinted(color, i) * wet.darkening(metalness);

        // Frost: as the hero's, an ice tint and normal.
        actor::Frost frost = actor::Frost(actor::surfaceState().y * actor::frostCover(vertexMask, ao, objectPos, uv0.xy));
        float3 nFrost = frost.normal(n, objectPos);
        color = frost.albedo(color);
        float3 highlight = actor::highlight(gDotV);

        // Dead: darker over the darkening's duration, unless held off (row 59's x).
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::bloodiness());
        float roughDetail = sets.roughnessMount(dye.roughness);

        // The blue noise's step this frame, which the fade and the layer's alpha both dither by.
        float dither = ditherNoise(i.position().xy);
        float alpha = mountVfxLayerAlpha(albedoTex.w, layer.mask, F.apply(layer.emNoise, i), layer.noise1, layer.noise2);

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = frost.roughness(roughDetail * wet.smoothing(metalness));
        s.metal = frost.metal(metalness);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = mul(nFrost, tbn);
        s.emission = HeroEmissiveMapped.term(mask, emMap, float4(0.0, 0.0, 0.0, 0.0));
        s.visible = i.color1().x >= dither * 0.995999992 + 0.00200000405;
        s.alpha = alpha > mat(NoiseOffset) + dither * mat(NoiseScale) ? 1.0 : 0.0;
        return s;
    }
};
