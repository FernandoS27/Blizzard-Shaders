// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The mercenaries' surface (`merc_opaque`): the mount's maps and detail normals,
// undyed, under the hero's character fresnel, blood and hit flash.

implementing d4_shaders;

#define mat(name) D4_MAT_##name
// The CBMatTex row of the emissive colour map's transform (the translator's, as read).
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// Metal and AO in TEXCOORD12, albedo and the normal in 13, the detail maps in 14 and
/// 15's xy, the dye mask (which picks the detail set alone) in 15's zw, the emissive maps
/// in 16. The override colour lands on the rim twice: by the mapped normal's glow before
/// the fresnel, that glow dimmed by the blood with the emission, and last by the frosted
/// normal's.
public struct MercOpaque : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float4 uvA = i.texcoord12(), uvB = i.texcoord13(), uvC = i.texcoord14(), uvD = i.texcoord15();
        float4 uvE = i.texcoord16();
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
        s.albedo = lerp(lit, over.xyz, over.w * glow);
        s.roughness = d4FrostedRoughness(roughWet, frost);
        s.metal = d4FrostedMetal(metalness, frost);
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
