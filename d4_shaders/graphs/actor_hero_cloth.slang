// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The heroes' cloth (`hero_opaque_cloth`, `hero_opaque_alphatest_cloth` and their
// `_iridescent`, `hero_opaque_cloth_emissiveFlow`): the hero surface with a fuzzy sheen or an iridescence and a flow
// map's anisotropy.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name
// The CBMatTex row of the emissive colour map's transform (the translator's, as read).
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// Where a cloth program reads its flow map.
public interface IHeroFlow
{
    static float2 uv(Interpolants i);
}

/// No UV set feeds the flow map: it is read at its origin.
public struct HeroFlowNone : IHeroFlow
{
    public static float2 uv(Interpolants i) { return float2(0.0, 0.0); }
};

/// The flow map at the emissive map's UV set (`_iridescent`).
public struct HeroFlowSet16 : IHeroFlow
{
    public static float2 uv(Interpolants i) { return i.texcoord16().xy; }
};

/// `_iridescent`: the flow map takes TEXCOORD16's xy, so the emissive maps move up.
public struct HeroIridescent : IHeroVariant
{
    public override static float4 emissiveUvs(Interpolants i) { return float4(i.texcoord16().zw, i.texcoord17().xy); }
};

/// `_emissiveFlow`: the dye mask's and detail sets' UVs one set down, and the emissive
/// mask pushed about by a distortion map.
public struct HeroEmissiveFlow : IHeroVariant
{
    public override static float4 baseUvs(Interpolants i) { return i.texcoord11(); }
    public override static float4 aoNormalUvs(Interpolants i) { return i.texcoord12(); }
    public override static float2 emissiveMaskUv(float4 uv0, Interpolants i)
    {
        return mat(EmissiveDistortion) * (sampleMap(tex106, i.texcoord15().zw).xy * 2.0 - 1.0) + uv0.xy;
    }
    public override static float frostMask(Interpolants i) { return i.texcoord10().z; }
    public override static float4 detailUvs(Interpolants i) { return i.texcoord13(); }
    public override static float4 detailUvs2(Interpolants i) { return i.texcoord14(); }
    public override static float4 emissiveUvs(Interpolants i) { return float4(i.texcoord15().xy, i.texcoord16().xy); }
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
        return actor::clothFuzz(color, viewDir, normal, mat(FuzzyShadingEffect), mat(FuzzyShadingPower));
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
                     powExp2(1.0 - tangentZ, mat(IridescentClothNormalPower));
        float2 rampUv = float2(irid, irid);
        float3 ramp = sampleMapWith(tex89, rampSampler, rampUv).xyz;
        float3 overlay = select(ramp > 0.5, 1.0 - ((1.0 - color) * 2.0) * (1.0 - ramp), (color * 2.0) * ramp);
        return ((mat(FuzzyShadingEffect) - 1.0) * exp2(grazing * mat(FuzzyShadingPower)) + 1.0) * lerp(color, overlay, irid);
    }
};

/// The hero surface, the override colour also laid before the hit flash, then the
/// cloth's albedo where the cloth mask and the metal leave it.
public struct HeroCloth<D : IHeroDissolve, L : IHeroVariant, W : IHeroFlow, S : IHeroClothShading> : actor::IAnisoGraph
{
    public static float3 flow(Interpolants i)
    {
        float2 flowXy = sampleMap(tex88, W.uv(i)).xy * 2.0 - 1.0;
        return float3(flowXy, mat(AnisoFlowMapStrength));
    }

    public static actor::Surface evaluate(Interpolants i)
    {
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 objectPos = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float4 uvA = L.baseUvs(i), uvB = L.aoNormalUvs(i), uvC = L.detailUvs(i), uvD = L.detailUvs2(i);
        float4 uvE = L.emissiveUvs(i);
        float vertexMask = L.frostMask(i);

        actor::DetailSets sets = actor::DetailSets(uvD.zw, uvC.xy, uvC.zw, uvD.xy);

        // Normal: the base map, then each detail set's map laid over it.
        float3 n = sets.laidLastStepwise(unpackNormal(sampleMap(normal, uvB.zw).xy));

        float3x3 tbn = i.tangentFrame();
        float3 viewNormal = mul(n, tbn);

        float ao = sampleMap(ao, uvB.xy).x;
        float3 viewDir = normalize(-viewPos);
        float3 viewVec = normalize(viewDir);
        float nDotV = dot(viewVec, normalize(viewNormal));
        float gDotV = dot(viewVec, normalize(geomNormal));

        float flash = actor::hitFlashFresnel(viewNormal, geomNormal, viewDir);

        // Frost: an ice tint and normal where the frozen state and the vertex mask allow.
        actor::Frost frost = actor::Frost(actor::surfaceState().y * actor::frostCover(vertexMask, ao, objectPos, uv0.xy));

        // The dye: a ramp coordinate from the dye texture by the material's levels,
        // the channel's ramp of three colours and its roughness offset.
        float3 albedoMap = sampleMap(albedo, uvA.zw).xyz;
        actor::Dye dye = actor::Dye(uv0.xy, sets.mask, albedoMap, sampleMap(roughness, uv0.xy).x);

        // Emission: the mask (optionally sharpened), the fresnel-weighted map and the colour.
        float2 uvEm = L.emissiveMaskUv(uv0, i);
        float emMask = sampleMap(tex86, uvEm).x;
        float twoSided = mat(FresnelDoubleSided);
        float mask = actor::emissiveSharpen(emMask);
        float emMap = actor::emissiveMap(uvE.xy, gDotV);

        float roughDetail = sets.roughness(dye.roughness);
        float3 nFrosted = frost.normal(n, objectPos);
        float emLerp = mask * mat(EmissiveColorLerp) + emMap;
        float3 emColor = actor::emissiveColor(objectPos, uvE.zw, D4_MATTEX_EMISSIVE);
        float3 base = L.dye(albedoMap, dye);
        float3 nvFrosted = mul(nFrosted, tbn);
        float chrFresnel = ((sampleMap(worldDyeMask, uv0.xy).x *
                             actor::fresnel(nDotV, twoSided, mat(FresnelPower), mat(FresnelSlope))) *
                            mat(FresnelStrength)) * roughDetail;
        float3 color = lerp(base, emColor, emLerp);
        float3 nvFrostedUnit = normalize(nvFrosted);
        actor::Blood blood = actor::Blood(tex159, objectPos, mat(BloodinessBias), mat(BloodColor).w);
        actor::HitFlash hit = actor::HitFlash(flash, viewPos);
        float metalMap = mat(UsesDyeOpacityPackedTexture) > 0.5 ? L.packedMetal(dye.tex) : sampleMap(metal, uvA.xy).x;
        float metalness = metalMap - metalMap * blood.cover;
        color = saturate(color * chrFresnel * mat(CharacterFresnelToggle) + color);
        float height = actor::boundsHeight(objectPos);
        color = blood.albedo(color);
        // The override colour on the rim before the hit flash too, by the mapped normal's glow.
        float glowBefore = actor::rimGlow(normalize(viewNormal), height);
        float4 over = actor::overrideColor();
        color = lerp(color, over.xyz, over.w * glowBefore);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        float highlightFresnel = actor::highlightFresnel(gDotV);
        float3 highlight = actor::highlightColor() * highlightFresnel;
        color = hit.over(color) * wet.darkening(metalness);
        float glow = actor::rimGlow(nvFrostedUnit, height);
        float3 lit = actor::highlighted(frost.albedo(color), highlight);
        float roughWet = wet.smoothing(metalness) * blood.roughness(roughDetail);

        actor::Surface s;
        float3 overlaid = lerp(lit, over.xyz, over.w * glow);
        float3 fuzzy = S.albedo(overlaid, viewDir, nvFrostedUnit, nFrosted.z);
        s.roughness = frost.roughness(roughWet);
        s.metal = frost.metal(metalness);
        s.albedo = lerp(fuzzy, overlaid, saturate((s.metal + 1.0) - sampleMap(tex108, uv0.xy).x));
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = nvFrosted;
        s.emission = mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (hit.emission() + glowBefore) +
                             ((mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier)) *
                                 blood.emissionScale()) /
                             readExposure(tex151, exposureSampler) +
                         glow;
        s.visible = fadeKept(i);
        s.alpha = D.alpha(sampleMap(albedo, uvA.zw).w, actor::boundsAngle(objectPos), i);
        return s;
    }
};
