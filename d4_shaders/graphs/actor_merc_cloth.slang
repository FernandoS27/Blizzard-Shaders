// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The mercenaries' cloth (`merc_opaque_cloth`): the mercenary's surface with the hero
// cloth's fuzzy sheen and a flow map's anisotropy.

implementing d4_shaders;

#define mat(name) D4_MAT_##name
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// As the mercenary's, the emissive maps in TEXCOORD16's zw and 17's xy (the flow map
/// takes 16's xy); the cloth's albedo where the cloth mask and the metal leave it.
public struct MercCloth : ID4ActorAnisoGraph
{
    public static float3 flow(D4Interpolants i)
    {
        float2 flowXy = d4Sample(tex88, i.texcoord16().xy).xy * 2.0 - 1.0;
        return float3(flowXy, mat(AnisoFlowMapStrength));
    }

    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float4 uvA = i.texcoord12(), uvB = i.texcoord13(), uvC = i.texcoord14(), uvD = i.texcoord15();
        float4 uvE = float4(i.texcoord16().zw, i.texcoord17().xy);
        float vertexMask = i.texcoord11().z;

        D4DetailSets sets = D4DetailSets(uvD.zw, uvC.xy, uvC.zw, uvD.xy);

        // Normal: the base map, then each detail set's map laid over it.
        float3 n = sets.laid(d4UnpackNormal(d4Sample(normal, uvB.zw).xy));

        float3x3 tbn = i.tangentFrame();
        float3 nv = mul(n, tbn);

        float ao = d4Sample(ao, uvA.zw).x;
        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float nDotV = dot(v, normalize(nv));
        float gDotV = dot(v, normalize(g));
        float height = d4BoundsHeight(obj);

        float flash = d4HitFlashFresnel(nv, g, vd);

        // Frost: an ice tint and normal where the frozen state and the vertex mask allow.
        float frost = d4ActorSurfaceState().y * d4FrostCover(vertexMask, ao, obj, uv0.xy);

        // Emission: the mask, the fresnel-weighted map and the colour.
        float mask = d4Sample(tex86, mat(ZSwitchUVsetsEmissive) == 1.0 ? uv0.zw : uv0.xy).x;
        float twoSided = mat(FresnelDoubleSided);
        float emMap = d4ActorEmissiveMap(uvE.xy, gDotV);
        float emLerp = mask * mat(EmissiveColorLerp) + emMap;
        float3 emColor = d4ActorEmissiveColor(obj, uvE.zw, D4_MATTEX_EMISSIVE);

        float roughDetail = sets.roughness(d4Sample(roughness, uv0.xy).x);
        float3 nFrosted = d4FrostNormal(n, frost, obj);
        float3 nvFrosted = mul(nFrosted, tbn);
        float3 nvFrostedUnit = normalize(nvFrosted);
        float chrFresnel = ((d4Sample(worldDyeMask, uv0.xy).x *
                             d4ActorFresnel(nDotV, twoSided, mat(FresnelPower), mat(FresnelSlope))) *
                            mat(FresnelStrength)) * roughDetail;

        float glowBefore = d4ActorRimGlow(normalize(nv), height);
        float4 over = d4ActorOverrideColor();
        float4 albedoMap = d4Sample(albedo, uvB.xy);
        float3 color = lerp(albedoMap.xyz, emColor, emLerp);
        color = lerp(color, over.xyz, over.w * glowBefore);
        color = saturate(color * chrFresnel * mat(CharacterFresnelToggle) + color);
        float blood = d4ActorBlood(tex159, obj, mat(BloodinessBias), mat(BloodColor).w);
        color = lerp(color, mat(BloodColor).xyz, blood);
        float metalMap = d4Sample(metal, uvA.xy).x;
        float metalness = metalMap - metalMap * blood;

        D4ActorHitFlash hit = D4ActorHitFlash(flash, p);
        float wet = d4ActorWetness();
        float highlightFresnel = d4ActorHighlightFresnel(gDotV);
        float3 highlight = d4HighlightColor() * highlightFresnel;
        color = hit.over(color) * d4WetDarken(metalness, wet);
        float glow = d4ActorRimGlow(nvFrostedUnit, height);
        float3 lit = d4Highlighted(d4Frosted(color, frost), highlight);
        float roughWet = d4WetRoughness(metalness, wet) * d4BloodiedRoughness(roughDetail, blood);

        D4ActorSurface s;
        float3 overlaid = lerp(lit, over.xyz, over.w * glow);
        float3 fuzzy = d4ClothFuzz(overlaid, vd, nvFrostedUnit, mat(FuzzyShadingEffect), mat(FuzzyShadingPower));
        s.roughness = d4FrostedRoughness(roughWet, frost);
        s.metal = d4FrostedMetal(metalness, frost);
        s.albedo = lerp(fuzzy, overlaid, saturate((s.metal + 1.0) - d4Sample(tex108, uv0.xy).x));
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = nvFrosted;
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         ((mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier) + glowBefore) *
                                 d4BloodEmissionScale(blood) +
                             hit.emission()) /
                         d4Exposure(tex151, exposureSampler) +
                     glow;
        s.visible = d4FadeKept(i);
        s.alpha = albedoMap.w;
        return s;
    }
};
