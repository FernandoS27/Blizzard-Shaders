// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The heroes' cloth (`hero_opaque_cloth`, `hero_opaque_alphatest_cloth` and their
// `_iridescent`, `hero_opaque_cloth_emissiveFlow`): the hero surface with a fuzzy sheen or an iridescence and a flow
// map's anisotropy.

implementing d4_shaders;

#define mat(name) D4_MAT_##name
// The CBMatTex row of the emissive colour map's transform (the translator's, as read).
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// Where a cloth program reads its flow map.
public interface IHeroFlow
{
    static float2 uv(D4Interpolants i);
}

/// No UV set feeds the flow map: it is read at its origin.
public struct HeroFlowNone : IHeroFlow
{
    public static float2 uv(D4Interpolants i) { return float2(0.0, 0.0); }
};

/// The flow map at the emissive map's UV set (`_iridescent`).
public struct HeroFlowSet16 : IHeroFlow
{
    public static float2 uv(D4Interpolants i) { return i.texcoord16().xy; }
};

/// `_iridescent`: the flow map takes TEXCOORD16's xy, so the emissive maps move up.
public struct HeroIridescent : IHeroVariant
{
    public override static float4 emissiveUvs(D4Interpolants i) { return float4(i.texcoord16().zw, i.texcoord17().xy); }
};

/// `_emissiveFlow`: the dye mask's and detail sets' UVs one set down, and the emissive
/// mask pushed about by a distortion map.
public struct HeroEmissiveFlow : IHeroVariant
{
    public override static float4 baseUvs(D4Interpolants i) { return i.texcoord11(); }
    public override static float4 aoNormalUvs(D4Interpolants i) { return i.texcoord12(); }
    public override static float2 emissiveMaskUv(float4 uv0, D4Interpolants i)
    {
        return mat(EmissiveDistortion) * (d4Sample(tex106, i.texcoord15().zw).xy * 2.0 - 1.0) + uv0.xy;
    }
    public override static float frostMask(D4Interpolants i) { return i.texcoord10().z; }
    public override static float4 detailUvs(D4Interpolants i) { return i.texcoord13(); }
    public override static float4 detailUvs2(D4Interpolants i) { return i.texcoord14(); }
    public override static float4 emissiveUvs(D4Interpolants i) { return float4(i.texcoord15().xy, i.texcoord16().xy); }
};

/// What a cloth does to its albedo: from the overlaid albedo, the view direction, the
/// final normal and the tangent-space normal's z.
public interface IHeroClothShading
{
    static float3 albedo(float3 color, float3 viewDir, float3 normal, float tangentZ);
}

public struct HeroClothFuzzy : IHeroClothShading
{
    public static float3 albedo(float3 color, float3 viewDir, float3 normal, float tangentZ)
    {
        return d4ClothFuzz(color, viewDir, normal, mat(FuzzyShadingEffect), mat(FuzzyShadingPower));
    }
};

/// `_iridescent`: a ramp, read by a fresnel that grazing views and bent normals raise,
/// overlaid on the albedo by that fresnel; then darkened face on, without the sheen.
public struct HeroClothIridescent : IHeroClothShading
{
    public static float3 albedo(float3 color, float3 viewDir, float3 normal, float tangentZ)
    {
        float grazing = log2(1.0 - abs(dot(viewDir, normal)));
        float irid = (exp2(grazing * mat(IridescentClothFresnelPower)) * mat(IridescentClothColorBoost)) *
                     d4Pow(1.0 - tangentZ, mat(IridescentClothNormalPower));
        float2 rampUv = float2(irid, irid);
        float3 ramp = d4SampleWith(tex89, rampSampler, rampUv).xyz;
        float3 overlay = select(ramp > 0.5, 1.0 - ((1.0 - color) * 2.0) * (1.0 - ramp), (color * 2.0) * ramp);
        return ((mat(FuzzyShadingEffect) - 1.0) * exp2(grazing * mat(FuzzyShadingPower)) + 1.0) * lerp(color, overlay, irid);
    }
};

/// The hero surface, the override colour also laid before the hit flash, then the
/// cloth's albedo where the cloth mask and the metal leave it.
public struct HeroCloth<D : IHeroDissolve, L : IHeroVariant, W : IHeroFlow, S : IHeroClothShading> : ID4ActorAnisoGraph
{
    public static float3 flow(D4Interpolants i)
    {
        float2 flowXy = d4Sample(tex88, W.uv(i)).xy * 2.0 - 1.0;
        return float3(flowXy, mat(AnisoFlowMapStrength));
    }

    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float4 uvA = L.baseUvs(i), uvB = L.aoNormalUvs(i), uvC = L.detailUvs(i), uvD = L.detailUvs2(i);
        float4 uvE = L.emissiveUvs(i);
        float vertexMask = L.frostMask(i);

        D4DetailSets sets = D4DetailSets(uvD.zw, uvC.xy, uvC.zw, uvD.xy);

        // Normal: the base map, then each detail set's map laid over it.
        float3 n = sets.laidLastStepwise(d4UnpackNormal(d4Sample(normal, uvB.zw).xy));

        float3x3 tbn = i.tangentFrame();
        float3 nv = mul(n, tbn);

        float ao = d4Sample(ao, uvB.xy).x;
        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float nDotV = dot(v, normalize(nv));
        float gDotV = dot(v, normalize(g));

        float flash = d4HitFlashFresnel(nv, g, vd);

        // Frost: an ice tint and normal where the frozen state and the vertex mask allow.
        float frost = d4ActorSurfaceState().y * d4FrostCover(vertexMask, ao, obj, uv0.xy);

        // The dye: a ramp coordinate from the dye texture by the material's levels,
        // the channel's ramp of three colours and its roughness offset.
        float3 albedoMap = d4Sample(albedo, uvA.zw).xyz;
        D4Dye dye = D4Dye(uv0.xy, sets.mask, albedoMap, d4Sample(roughness, uv0.xy).x);

        // Emission: the mask (optionally sharpened), the fresnel-weighted map and the colour.
        float2 uvEm = L.emissiveMaskUv(uv0, i);
        float emMask = d4Sample(tex86, uvEm).x;
        float twoSided = mat(FresnelDoubleSided);
        float mask = d4EmissiveSharpen(emMask);
        float emMap = d4ActorEmissiveMap(uvE.xy, gDotV);

        float roughDetail = sets.roughness(dye.roughness);
        float3 nFrosted = d4FrostNormal(n, frost, obj);
        float emLerp = mask * mat(EmissiveColorLerp) + emMap;
        float3 emColor = d4ActorEmissiveColor(obj, uvE.zw, D4_MATTEX_EMISSIVE);
        float3 base = L.dye(albedoMap, dye);
        float3 nvFrosted = mul(nFrosted, tbn);
        float chrFresnel = ((d4Sample(worldDyeMask, uv0.xy).x *
                             d4ActorFresnel(nDotV, twoSided, mat(FresnelPower), mat(FresnelSlope))) *
                            mat(FresnelStrength)) * roughDetail;
        float3 color = lerp(base, emColor, emLerp);
        float3 nvFrostedUnit = normalize(nvFrosted);
        float blood = d4ActorBlood(tex159, obj, mat(BloodinessBias), mat(BloodColor).w);
        D4ActorHitFlash hit = D4ActorHitFlash(flash, p);
        float metalMap = mat(UsesDyeOpacityPackedTexture) > 0.5 ? L.packedMetal(dye.tex) : d4Sample(metal, uvA.xy).x;
        float metalness = metalMap - metalMap * blood;
        color = saturate(color * chrFresnel * mat(CharacterFresnelToggle) + color);
        float height = d4BoundsHeight(obj);
        color = lerp(color, mat(BloodColor).xyz, blood);
        // The override colour on the rim before the hit flash too, by the mapped normal's glow.
        float glowBefore = d4ActorRimGlow(normalize(nv), height);
        float4 over = d4ActorOverrideColor();
        color = lerp(color, over.xyz, over.w * glowBefore);
        float wet = d4ActorWetness();
        float highlightFresnel = d4ActorHighlightFresnel(gDotV);
        float3 highlight = d4HighlightColor() * highlightFresnel;
        color = hit.over(color) * d4WetDarken(metalness, wet);
        float glow = d4ActorRimGlow(nvFrostedUnit, height);
        float3 lit = d4Highlighted(d4Frosted(color, frost), highlight);
        float roughWet = d4WetRoughness(metalness, wet) * d4BloodiedRoughness(roughDetail, blood);

        D4ActorSurface s;
        float3 overlaid = lerp(lit, over.xyz, over.w * glow);
        float3 fuzzy = S.albedo(overlaid, vd, nvFrostedUnit, nFrosted.z);
        s.roughness = d4FrostedRoughness(roughWet, frost);
        s.metal = d4FrostedMetal(metalness, frost);
        s.albedo = lerp(fuzzy, overlaid, saturate((s.metal + 1.0) - d4Sample(tex108, uv0.xy).x));
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = nvFrosted;
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (hit.emission() + glowBefore) +
                             ((mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier)) *
                                 d4BloodEmissionScale(blood)) /
                             d4Exposure(tex151, exposureSampler) +
                         glow;
        s.visible = d4FadeKept(i);
        s.alpha = D.alpha(d4Sample(albedo, uvA.zw).w, d4BoundsAngle(obj), i);
        return s;
    }
};
