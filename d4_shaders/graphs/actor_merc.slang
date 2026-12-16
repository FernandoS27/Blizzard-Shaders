// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The mercenaries' surface (`merc_opaque`): the mount's maps and detail normals,
// undyed, under the hero's character fresnel, blood and hit flash.

implementing d4_shaders;
using namespace diablo4;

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
public struct MercOpaque : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 objectPos = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float4 uvA = i.texcoord12(), uvB = i.texcoord13(), uvC = i.texcoord14(), uvD = i.texcoord15();
        float4 uvE = i.texcoord16();
        float vertexMask = i.texcoord11().z;

        actor::DetailSets sets = actor::DetailSets(uvD.zw, uvC.xy, uvC.zw, uvD.xy);

        // Normal: the base map, then each detail set's map laid over it.
        float3 n = sets.laid(unpackNormal(sampleMap(normal, uvB.zw).xy));

        float3x3 tbn = i.tangentFrame();
        float3 viewNormal = mul(n, tbn);

        float ao = sampleMap(ao, uvA.zw).x;
        float3 viewDir = normalize(-viewPos);
        float3 viewVec = normalize(viewDir);
        float nDotV = dot(viewVec, normalize(viewNormal));
        float gDotV = dot(viewVec, normalize(geomNormal));
        float height = actor::boundsHeight(objectPos);

        float flash = actor::hitFlashFresnel(viewNormal, geomNormal, viewDir);

        // Frost: an ice tint and normal where the frozen state and the vertex mask allow.
        actor::Frost frost = actor::Frost(actor::surfaceState().y * actor::frostCover(vertexMask, ao, objectPos, uv0.xy));

        // Emission: the mask, the fresnel-weighted map and the colour.
        float mask = sampleMap(tex86, mat(ZSwitchUVsetsEmissive) == UvSet.Second ? uv0.zw : uv0.xy).x;
        float twoSided = mat(FresnelDoubleSided);
        float emMap = actor::emissiveMap(uvE.xy, gDotV);
        float emLerp = mask * mat(EmissiveColorLerp) + emMap;
        float3 emColor = actor::emissiveColor(objectPos, uvE.zw, D4_MATTEX_EMISSIVE);

        float roughDetail = sets.roughness(sampleMap(roughness, uv0.xy).x);
        float3 nFrosted = frost.normal(n, objectPos);
        float3 nvFrosted = mul(nFrosted, tbn);
        float3 nvFrostedUnit = normalize(nvFrosted);
        float chrFresnel = ((sampleMap(worldDyeMask, uv0.xy).x *
                             actor::fresnel(nDotV, twoSided, mat(FresnelPower), mat(FresnelSlope))) *
                            mat(FresnelStrength)) * roughDetail;

        float glowBefore = actor::rimGlow(normalize(viewNormal), height);
        float4 over = actor::overrideColor();
        float4 albedoMap = sampleMap(albedo, uvB.xy);
        float3 color = lerp(albedoMap.xyz, emColor, emLerp);
        color = lerp(color, over.xyz, over.w * glowBefore);
        color = saturate(color * chrFresnel * mat(CharacterFresnelToggle) + color);
        actor::Blood blood = actor::Blood(tex159, objectPos, mat(BloodinessBias), mat(BloodColor).w);
        color = blood.albedo(color);
        float metalMap = sampleMap(metal, uvA.xy).x;
        float metalness = metalMap - metalMap * blood.cover;

        actor::HitFlash hit = actor::HitFlash(flash, viewPos);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        float highlightFresnel = actor::highlightFresnel(gDotV);
        float3 highlight = actor::highlightColor() * highlightFresnel;
        color = hit.over(color) * wet.darkening(metalness);
        float glow = actor::rimGlow(nvFrostedUnit, height);
        float3 lit = actor::highlighted(frost.albedo(color), highlight);
        float roughWet = wet.smoothing(metalness) * blood.roughness(roughDetail);

        actor::Surface s;
        s.albedo = lerp(lit, over.xyz, over.w * glow);
        s.roughness = frost.roughness(roughWet);
        s.metal = frost.metal(metalness);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = nvFrosted;
        s.emission = mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         ((mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier) + glowBefore) *
                                 blood.emissionScale() +
                             hit.emission()) /
                         readExposure(tex151, exposureSampler) +
                     glow;
        s.visible = fadeKept(i);
        s.alpha = albedoMap.w;
        return s;
    }
};
