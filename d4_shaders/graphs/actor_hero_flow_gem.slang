// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The heroes' flowing gems (`hero_opaque_flowGem`): the items' gem over the hero's
// surface, its gradient also lifting the emissive mask.

implementing d4_shaders;

#define mat(name) D4_MAT_##name
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// Metal and albedo in TEXCOORD12, the first noise's UV in 13's xy and the normal in its
/// zw, the second noise's UV in 14's xy and the emissive map in its zw, the distortion in
/// 15's xy and the emissive colour in its zw, translucency and AO in 16, detail sets 1
/// and 2 in 17, the dye mask and set 3 in 18, the gem mask in 19's xy.
public struct HeroFlowGem : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 t = i.viewTangent();
        float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float4 uvA = i.texcoord12(), uvB = float4(i.texcoord16().zw, i.texcoord13().zw), uvC = i.texcoord17();
        float4 uvD = float4(i.texcoord18().zw, i.texcoord18().xy);
        float4 uvE = float4(i.texcoord14().zw, i.texcoord15().zw);
        float vertexMask = i.texcoord11().z;
        float2 bounds = float2(d4BoundsAngle(obj), 1.0 - d4BoundsAt(obj, 2));
        bool uvSets = mat(FlowGemUVMethod) == 1.0;

        D4DetailSets sets = D4DetailSets(uvD.zw, uvC.xy, uvC.zw, uvD.xy);

        // Normal: the base map, then each detail set's map laid over it.
        float2 baseXy = d4Sample(normal, uvB.zw).xy * 2.0 - 1.0;
        float baseZ = d4NormalZ(baseXy);
        float3 n = sets.laidStepwise(float3(baseXy, baseZ));

        float3x3 tbn = i.tangentFrame();
        float3 nv = mul(n, tbn);

        float ao = d4Sample(ao, uvB.xy).x;
        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float nDotV = dot(v, normalize(nv));
        float gDotV = dot(v, normalize(g));

        // The gem: its noise, its gradient, and the translucency by the base normal's fresnel.
        float alphaNoise = flowGemNoise(uvSets ? i.texcoord15().xy : bounds, uvSets ? i.texcoord13().xy : bounds,
                                        uvSets ? i.texcoord14().xy : bounds, p, g, t, gDotV);
        float3 nvBase = mul(float3(baseXy, baseZ), tbn);
        float gemFresnel = d4ActorFresnel(dot(v, normalize(nvBase)), mat(FresnelDoubleSided), mat(FresnelPower), mat(FresnelSlope));
        float3 grad = flowGemGradient(alphaNoise, obj);
        float gemMask = d4Sample(tex93, i.texcoord19().xy).x;

        float flash = d4HitFlashFresnel(nv, g, vd);

        // Frost: an ice tint and normal where the frozen state and the vertex mask allow.
        float frost = d4ActorSurfaceState().y * d4FrostCover(vertexMask, ao, obj, uv0.xy);

        // The dye: a ramp coordinate from the dye texture by the material's levels,
        // the channel's ramp of three colours and its roughness offset.
        float3 albedoMap = flowGemBase(d4Sample(albedo, uvA.zw).xyz, gemMask, grad, d4Sample(tex203, i.texcoord16().xy).x,
                                       gemFresnel);
        D4Dye dye = D4Dye(uv0.xy, sets.mask, albedoMap, d4Sample(roughness, uv0.xy).x);

        // Emission: the mask (optionally sharpened), the fresnel-weighted map and the colour.
        float2 uvEm = mat(ZSwitchUVsetsEmissive) == 1.0 ? uv0.zw : uv0.xy;
        float sharpen = min(mat(EmissiveSharpenMiddleValue), mat(EmissiveSharpenWidth));
        float emMask = (mat(EmissiveAddMultiplier) * grad.x) * gemMask + d4Sample(tex86, uvEm).x;
        float twoSided = mat(FresnelDoubleSided);
        float2 uvColor = mat(EmissiveColorTextureUV) == 1.0 ? bounds : uvE.zw;
        float mask = mat(UseSharpen) > 0.5 ? saturate(((emMask - mat(EmissiveSharpenMiddleValue)) + sharpen) / (sharpen * 2.0))
                                           : emMask;
        float emMap = d4ActorEmissiveMap(uvE.xy, gDotV);

        float roughDetail = sets.roughness(dye.roughness);
        float3 nFrosted = d4FrostNormal(n, frost, obj);
        float emLerp = mask * mat(EmissiveColorLerp) + emMap;
        float3 emColor = mat(EmissiveColorSource) == 1.0 ? d4Sample(tex11, d4MatTexTransform(D4_MATTEX_EMISSIVE, uvColor)).xyz
                                                         : mat(EmissiveColor).xyz;
        float3 base = dye.over(albedoMap);
        float3 nvFrosted = mul(nFrosted, tbn);
        float chrFresnel = ((d4Sample(worldDyeMask, uv0.xy).x *
                             d4ActorFresnel(nDotV, twoSided, mat(FresnelPower), mat(FresnelSlope))) *
                            mat(FresnelStrength)) * roughDetail;
        float3 color = lerp(base, emColor, emLerp);
        float3 nvFrostedUnit = normalize(nvFrosted);
        float blood = d4ActorBlood(tex159, obj, mat(BloodinessBias), mat(BloodColor).w);
        D4ActorHitFlash hit = D4ActorHitFlash(flash, p);
        float metalMap = mat(UsesDyeOpacityPackedTexture) > 0.5 ? dye.tex.z : d4Sample(metal, uvA.xy).x;
        float metalness = metalMap - metalMap * blood;
        color = saturate(color * chrFresnel * mat(CharacterFresnelToggle) + color);
        float height = d4BoundsHeight(obj);
        color = lerp(color, mat(BloodColor).xyz, blood);
        float wet = d4ActorWetness();
        float highlightFresnel = d4ActorHighlightFresnel(gDotV);
        float3 highlight = d4HighlightColor() * highlightFresnel;
        color = hit.over(color) * d4WetDarken(metalness, wet);
        float glow = d4ActorRimGlow(nvFrostedUnit, height);
        float3 lit = d4Highlighted(d4Frosted(color, frost), highlight);
        float roughWet = d4WetRoughness(metalness, wet) * d4BloodiedRoughness(roughDetail, blood);
        float4 over = d4ActorOverrideColor();

        D4ActorSurface s;
        s.albedo = lerp(lit, over.xyz, over.w * glow);
        s.roughness = d4FrostedRoughness(roughWet, frost);
        s.metal = d4FrostedMetal(metalness, frost);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = nvFrosted;
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         ((mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier)) *
                             d4BloodEmissionScale(blood) +
                         hit.emission()) / d4Exposure(tex151, exposureSampler) + glow;
        s.visible = d4FadeKept(i);
        s.alpha = d4Sample(albedo, uvA.zw).w;
        return s;
    }
};
