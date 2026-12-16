// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The heroes' flowing gems (`hero_opaque_flowGem`): the items' gem over the hero's
// surface, its gradient also lifting the emissive mask.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// Metal and albedo in TEXCOORD12, the first noise's UV in 13's xy and the normal in its
/// zw, the second noise's UV in 14's xy and the emissive map in its zw, the distortion in
/// 15's xy and the emissive colour in its zw, translucency and AO in 16, detail sets 1
/// and 2 in 17, the dye mask and set 3 in 18, the gem mask in 19's xy.
public struct HeroFlowGem : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 tangent = i.viewTangent();
        float4 objectPos = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float4 uvA = i.texcoord12(), uvB = float4(i.texcoord16().zw, i.texcoord13().zw), uvC = i.texcoord17();
        float4 uvD = float4(i.texcoord18().zw, i.texcoord18().xy);
        float4 uvE = float4(i.texcoord14().zw, i.texcoord15().zw);
        float vertexMask = i.texcoord11().z;
        float2 bounds = actor::boundsCylinderUv(objectPos);
        bool uvSets = mat(FlowGemUVMethod) == GemUv.UvSets;

        actor::DetailSets sets = actor::DetailSets(uvD.zw, uvC.xy, uvC.zw, uvD.xy);

        // Normal: the base map, then each detail set's map laid over it.
        float2 baseXy = sampleMap(normal, uvB.zw).xy * 2.0 - 1.0;
        float baseZ = normalZ(baseXy);
        float3 n = sets.laidStepwise(float3(baseXy, baseZ));

        float3x3 tbn = i.tangentFrame();
        float3 viewNormal = mul(n, tbn);

        float ao = sampleMap(ao, uvB.xy).x;
        float3 viewDir = normalize(-viewPos);
        float3 viewVec = normalize(viewDir);
        float nDotV = dot(viewVec, normalize(viewNormal));
        float gDotV = dot(viewVec, normalize(geomNormal));

        // The gem: its noise, its gradient, and the translucency by the base normal's fresnel.
        float alphaNoise = flowGemNoise(uvSets ? i.texcoord15().xy : bounds, uvSets ? i.texcoord13().xy : bounds,
                                        uvSets ? i.texcoord14().xy : bounds, viewPos, geomNormal, tangent, gDotV);
        float3 nvBase = mul(float3(baseXy, baseZ), tbn);
        float gemFresnel = actor::fresnel(dot(viewVec, normalize(nvBase)), mat(FresnelDoubleSided), mat(FresnelPower), mat(FresnelSlope));
        float3 grad = flowGemGradient(alphaNoise, objectPos);
        float gemMask = sampleMap(tex93, i.texcoord19().xy).x;

        float flash = actor::hitFlashFresnel(viewNormal, geomNormal, viewDir);

        // Frost: an ice tint and normal where the frozen state and the vertex mask allow.
        actor::Frost frost = actor::Frost(actor::surfaceState().y * actor::frostCover(vertexMask, ao, objectPos, uv0.xy));

        // The dye: a ramp coordinate from the dye texture by the material's levels,
        // the channel's ramp of three colours and its roughness offset.
        float3 albedoMap = flowGemBase(sampleMap(albedo, uvA.zw).xyz, gemMask, grad, sampleMap(tex203, i.texcoord16().xy).x,
                                       gemFresnel);
        actor::Dye dye = actor::Dye(uv0.xy, sets.mask, albedoMap, sampleMap(roughness, uv0.xy).x);

        // Emission: the mask (optionally sharpened), the fresnel-weighted map and the colour.
        float2 uvEm = mat(ZSwitchUVsetsEmissive) == UvSet.Second ? uv0.zw : uv0.xy;
        float sharpen = min(mat(EmissiveSharpenMiddleValue), mat(EmissiveSharpenWidth));
        float emMask = (mat(EmissiveAddMultiplier) * grad.x) * gemMask + sampleMap(tex86, uvEm).x;
        float twoSided = mat(FresnelDoubleSided);
        float2 uvColor = mat(EmissiveColorTextureUV) == MapUv.BoundsCylinder ? bounds : uvE.zw;
        float mask = mat(UseSharpen) > 0.5 ? saturate(((emMask - mat(EmissiveSharpenMiddleValue)) + sharpen) / (sharpen * 2.0))
                                           : emMask;
        float emMap = actor::emissiveMap(uvE.xy, gDotV);

        float roughDetail = sets.roughness(dye.roughness);
        float3 nFrosted = frost.normal(n, objectPos);
        float emLerp = mask * mat(EmissiveColorLerp) + emMap;
        float3 emColor = mat(EmissiveColorSource) == ColorSource.Texture ? sampleMap(tex11, matTexTransform(D4_MATTEX_EMISSIVE, uvColor)).xyz
                                                         : mat(EmissiveColor).xyz;
        float3 base = dye.over(albedoMap);
        float3 nvFrosted = mul(nFrosted, tbn);
        float chrFresnel = ((sampleMap(worldDyeMask, uv0.xy).x *
                             actor::fresnel(nDotV, twoSided, mat(FresnelPower), mat(FresnelSlope))) *
                            mat(FresnelStrength)) * roughDetail;
        float3 color = lerp(base, emColor, emLerp);
        float3 nvFrostedUnit = normalize(nvFrosted);
        actor::Blood blood = actor::Blood(tex159, objectPos, mat(BloodinessBias), mat(BloodColor).w);
        actor::HitFlash hit = actor::HitFlash(flash, viewPos);
        float metalMap = mat(UsesDyeOpacityPackedTexture) > 0.5 ? dye.tex.z : sampleMap(metal, uvA.xy).x;
        float metalness = metalMap - metalMap * blood.cover;
        color = saturate(color * chrFresnel * mat(CharacterFresnelToggle) + color);
        float height = actor::boundsHeight(objectPos);
        color = blood.albedo(color);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        float highlightFresnel = actor::highlightFresnel(gDotV);
        float3 highlight = actor::highlightColor() * highlightFresnel;
        color = hit.over(color) * wet.darkening(metalness);
        float glow = actor::rimGlow(nvFrostedUnit, height);
        float3 lit = actor::highlighted(frost.albedo(color), highlight);
        float roughWet = wet.smoothing(metalness) * blood.roughness(roughDetail);
        float4 over = actor::overrideColor();

        actor::Surface s;
        s.albedo = lerp(lit, over.xyz, over.w * glow);
        s.roughness = frost.roughness(roughWet);
        s.metal = frost.metal(metalness);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = nvFrosted;
        s.emission = mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         ((mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier)) *
                             blood.emissionScale() +
                         hit.emission()) / readExposure(tex151, exposureSampler) + glow;
        s.visible = fadeKept(i);
        s.alpha = sampleMap(albedo, uvA.zw).w;
        return s;
    }
};
