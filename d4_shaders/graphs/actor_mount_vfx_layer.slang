// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The mounts' VFX layer without the dithered blur (`mount_opaque_vfxLayer`): the layer's
// alpha tested, its emission as the heroes' (graphs/actor_mount_vfx.slang has the blur's);
// and `mount_opaque_vfxLayer_dithered`: the mount's own emission, the layer colouring the
// albedo and its alpha dithered against the blue noise.

implementing d4_shaders;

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
    static float apply(float emNoise, D4Interpolants i);
}

public struct MountVfxFresnelOff : IMountVfxFresnel
{
    public static float apply(float emNoise, D4Interpolants i) { return emNoise; }
};

/// Permutation 12: the fresnel in TEXCOORD20's x.
public struct MountVfxFresnel20 : IMountVfxFresnel
{
    public static float apply(float emNoise, D4Interpolants i)
    {
        return emNoise * (mat(FresnelLerpToWhite) * (1.0 - i.texcoord20().x) + i.texcoord20().x);
    }
};

/// Laid out as MountVfxLayer; the layer's alpha tested and no vertex fresnel.
public struct MountVfxLayerTested : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float4 uvA = float4(i.texcoord12().xy, i.texcoord13().xy), uvB = float4(i.texcoord12().zw, i.texcoord13().zw);
        float4 uvC = i.texcoord14(), uvD = i.texcoord16();
        float vertexMask = i.texcoord11().z;

        D4DetailSets sets = D4DetailSets(uvD.zw, uvC.xy, uvC.zw, uvD.xy);

        // Normal: the base map, then each detail set's map laid over it.
        float3 n = sets.laidStepwise(d4UnpackNormal(d4Sample(normal, uvB.zw).xy));

        float3x3 tbn = i.tangentFrame();
        float3 nv = mul(n, tbn);

        float ao = d4Sample(ao, uvB.xy).x;
        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float gDotV = dot(v, normalize(g));
        float height = d4BoundsHeight(obj);

        HeroVfxLayerNode layer = HeroVfxLayerNode.make(uv0, obj);

        // The dye: as the hero's.
        float4 albedoTex = d4Sample(albedo, uvA.zw);
        float3 albedoMap = albedoTex.xyz;
        D4Dye dye = D4Dye(uv0.xy, sets.mask, albedoMap, d4Sample(roughness, uv0.xy).x);
        float metalness = mat(UsesDyeOpacityPackedTexture) > 0.5 ? dye.tex.z : d4Sample(metal, uvA.xy).x;

        // Emission: the emissive mask's, toward the layer's noise through its map.
        float emMask = d4Sample(tex86, mat(ZSwitchUVsetsEmissive) == 1.0 ? uv0.zw : uv0.xy).x *
                       mat(ChrVfxLayerEmissiveTextureMultiplier);
        float layerEm = (mat(ChrVfxLayerEmissiveMultiplier) * layer.emNoise) * layer.emissiveMap();

        // The override colour on the rim, before the vertex colour and the wetness.
        float glow = d4ActorRimGlow(normalize(nv), height);
        float4 overrideColor = d4ActorOverrideColor();
        float3 base = dye.over(albedoMap);
        float3 color = lerp(base, layer.color, layer.colorWeight);
        color = lerp(color, overrideColor.xyz, overrideColor.w * glow);
        float wet = d4ActorWetness();
        color = d4VertexColorTinted(color, i) * d4WetDarken(metalness, wet);

        // Frost: as the hero's, an ice tint and normal.
        float frost = d4ActorSurfaceState().y * d4FrostCover(vertexMask, ao, obj, uv0.xy);
        float3 nFrost = d4FrostNormal(n, frost, obj);
        color = d4Frosted(color, frost);
        float3 highlight = d4ActorHighlight(gDotV);

        // Dead: darker over the darkening's duration, unless held off (row 59's x).
        float death = d4DeathDarken(mat(DeathDarkenDuration), d4Bloodiness());
        float roughDetail = sets.roughnessMount(dye.roughness);

        D4ActorSurface s;
        s.albedo = d4DarkenAndHighlight(color, death, highlight);
        s.roughness = d4FrostedRoughness(roughDetail * d4WetRoughness(metalness, wet), frost);
        s.metal = d4FrostedMetal(metalness, frost);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = mul(nFrost, tbn);
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (emMask + glow) + (layerEm - emMask) * layer.emWeight) /
                     d4Exposure(tex151, exposureSampler);
        s.visible = d4FadeKept(i);
        s.alpha = mountVfxLayerAlpha(albedoTex.w, layer.mask, layer.emNoise, layer.noise1, layer.noise2);
        return s;
    }
};

/// Metal and albedo in TEXCOORD12, the normal in 13's xy, the emissive map in 14's zw, the
/// emissive colour map's UV in 15's zw; AO in 16's xy, detail set 1 in 16's zw, set 2 and
/// the dye mask in 17, set 3 in 18's xy. No exposure: the emission is the emissive term.
public struct MountVfxLayerDithered<F : IMountVfxFresnel> : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float4 uvA = i.texcoord12();
        float4 uvC = float4(i.texcoord16().zw, i.texcoord17().xy), uvD = float4(i.texcoord18().xy, i.texcoord17().zw);
        float vertexMask = i.texcoord11().z;

        D4DetailSets sets = D4DetailSets(uvD.zw, uvC.xy, uvC.zw, uvD.xy);

        // Normal: the base map, then each detail set's map laid over it.
        float3 n = sets.laidStepwise(d4UnpackNormal(d4Sample(normal, i.texcoord13().xy).xy));

        float3x3 tbn = i.tangentFrame();
        float3 nv = mul(n, tbn);

        float ao = d4Sample(ao, i.texcoord16().xy).x;
        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float gDotV = dot(v, normalize(g));
        float height = d4BoundsHeight(obj);

        HeroVfxLayerNode layer = HeroVfxLayerNode.make(uv0, obj);

        // The dye: as the hero's.
        float4 albedoTex = d4Sample(albedo, uvA.zw);
        float3 albedoMap = albedoTex.xyz;
        D4Dye dye = D4Dye(uv0.xy, sets.mask, albedoMap, d4Sample(roughness, uv0.xy).x);
        float metalness = mat(UsesDyeOpacityPackedTexture) > 0.5 ? dye.tex.z : d4Sample(metal, uvA.xy).x;

        // Emission: the mask and the fresnel-weighted map; the colour laid under the layer's.
        float mask = d4Sample(tex86, mat(ZSwitchUVsetsEmissive) == 1.0 ? uv0.zw : uv0.xy).x;
        float emMap = d4ActorEmissiveMap(i.texcoord14().zw, gDotV);
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = mat(EmissiveColorSource) == 1.0 ? HeroEmissiveMapped.color(i.texcoord15().zw, obj, i)
                                                         : mat(EmissiveColor).xyz;

        // The override colour on the rim, before the vertex colour and the wetness.
        float4 overrideColor = d4ActorOverrideColor();
        float overrideWeight = d4RimOverrideWeight(d4RimShape(normalize(nv), height), height);
        float3 base = dye.over(albedoMap);
        float3 color = lerp(lerp(base, emColor, emLerp), layer.color, layer.colorWeight);
        color = lerp(color, overrideColor.xyz, overrideWeight);
        float wet = d4ActorWetness();
        color = d4VertexColorTinted(color, i) * d4WetDarken(metalness, wet);

        // Frost: as the hero's, an ice tint and normal.
        float frost = d4ActorSurfaceState().y * d4FrostCover(vertexMask, ao, obj, uv0.xy);
        float3 nFrost = d4FrostNormal(n, frost, obj);
        color = d4Frosted(color, frost);
        float3 highlight = d4ActorHighlight(gDotV);

        // Dead: darker over the darkening's duration, unless held off (row 59's x).
        float death = d4DeathDarken(mat(DeathDarkenDuration), d4Bloodiness());
        float roughDetail = sets.roughnessMount(dye.roughness);

        // The blue noise's step this frame, which the fade and the layer's alpha both dither by.
        float dither = d4DitherNoise(i.position().xy);
        float alpha = mountVfxLayerAlpha(albedoTex.w, layer.mask, F.apply(layer.emNoise, i), layer.noise1, layer.noise2);

        D4ActorSurface s;
        s.albedo = d4DarkenAndHighlight(color, death, highlight);
        s.roughness = d4FrostedRoughness(roughDetail * d4WetRoughness(metalness, wet), frost);
        s.metal = d4FrostedMetal(metalness, frost);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = mul(nFrost, tbn);
        s.emission = HeroEmissiveMapped.term(mask, emMap, float4(0.0, 0.0, 0.0, 0.0));
        s.visible = i.color1().x >= dither * 0.995999992 + 0.00200000405;
        s.alpha = alpha > mat(NoiseOffset) + dither * mat(NoiseScale) ? 1.0 : 0.0;
        return s;
    }
};
