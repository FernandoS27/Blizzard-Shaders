// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `monster_opaque_skin_randomVariation`: the monster skin with a second look (normal,
// colour, emissive mask, metal, roughness and AO) blended in by a variation mask, the
// colour shifted along a gradient by the actor's random value and darkened toward
// its edges, which the alpha test cuts.

implementing d4_shaders;

#define mat(name) D4_MAT_##name
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

// The variation mask's sampler (its register per slot).
#ifndef D4_S_variationSampler
#define D4_S_variationSampler s0
#endif
#ifdef D4_VK_BINDINGS
[[vk::binding(D4_VK_S_variationSampler, 2)]]
#endif
SamplerState variationSampler : register(D4_S_variationSampler);

/// Metal and the variant normal in TEXCOORD12, the variant roughness and albedo in 13,
/// an edge map and the subsurface mask in 14, AO and the second edge map in 15, the
/// normal and the translucency in 16, the variant AO and the emissive map in 17, the
/// emissive colour and the variation mask in 18.
public struct MonsterLayoutRandom : IMonsterLayout
{
    public static MonsterUvs uvs(D4Interpolants i)
    {
        MonsterUvs u;
        u.metal = i.texcoord12().xy;
        u.subsurface = i.texcoord14().zw;
        u.albedo = i.texcoord13().zw;
        u.ao = i.texcoord15().xy;
        u.normal = i.texcoord16().xy;
        u.translucency = i.texcoord16().zw;
        u.emissive = i.texcoord17().zw;
        u.emissiveColor = i.texcoord18().xy;
        u.dissolveNoise = float2(0.0, 0.0);
        u.dissolveSwipe = float2(0.0, 0.0);
        return u;
    }
};

public struct MonsterSkinRandom : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        MonsterUvs uv = MonsterLayoutRandom.uvs(i);
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float vertexMask = i.texcoord11().z;
        float variation = d4SampleWith(tex108, variationSampler, i.texcoord18().zw).x;

        float3 nVariant = d4UnpackNormal(d4Sample(tex48, i.texcoord12().zw).xy);
        float3 n = lerp(d4UnpackNormal(d4Sample(normal, uv.normal).xy), nVariant, variation);
        float edgeMap = d4Sample(tex97, i.texcoord14().xy).x * d4Sample(tex98, i.texcoord15().zw).x;
        float edge = saturate(d4Pow(edgeMap, mat(EdgeColorPower)));
        float3x3 tbn = i.tangentFrame();
        float3 nv = mul(n, tbn);

        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float gDotV = dot(v, normalize(g));

        float flash = d4HitFlashFresnel(nv, g, vd);

        // The colour: the variant's toward its edges, shifted along the gradient row the
        // actor's random value picks, the edge colour away from them.
        float4 albedoMap = d4Sample(albedo, uv.albedo);
        float3 base = lerp(albedoMap.xyz, d4Sample(tex11, uv0.xy).xyz, saturate((variation + 1.0) - edge));
        float shiftU = saturate(mat(ColorGradientUAdd) + dot(base, float3(0.212599993, 0.715200007, 0.0722000003)));
        float3 shifted = lerp(base, d4Sample(tex89, float2(shiftU, d4FrostScroll())).xyz * base, mat(ColorGradientIntensity));
        float3 edged = lerp(mat(EdgeColor).xyz * shifted, shifted, edge);

        float emMask = d4Sample(tex86, mat(ZSwitchUVsetsEmissive) == 1.0 ? uv0.zw : uv0.xy).x;
        float mask = lerp(emMask, d4Sample(tex201, uv0.xy).x, variation);
        float emMap = d4ActorEmissiveMap(uv.emissive, gDotV);
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = d4ActorEmissiveColor(obj, uv.emissiveColor, D4_MATTEX_EMISSIVE);

        float blood = d4ActorBlood(tex159, obj, mat(BloodinessBias), mat(BloodColor).w);
        D4ActorHitFlash hit = D4ActorHitFlash(flash, p);
        float metalMap = lerp(d4Sample(metal, uv.metal).x, mat(Metalness), variation);
        float metalness = metalMap - metalMap * blood;
        float height = d4BoundsHeight(obj);
        float glow = d4ActorRimGlow(normalize(nv), height);
        float4 over = d4ActorOverrideColor();

        float frost = d4FrostCoverFlat(vertexMask, obj, uv0.xy) *
                      (1.0 - d4Sample(tex145, uv.subsurface).x) * d4ActorSurfaceState().y;

        float3 color = lerp(edged, emColor, emLerp);
        color = lerp(color, mat(BloodColor).xyz, blood);
        color = lerp(color, over.xyz, over.w * glow);
        float wet = d4ActorWetness();
        color = hit.over(color) * d4WetDarkenMonster(metalness, wet);
        float highlightFresnel = d4ActorHighlightFresnel(gDotV);
        color = d4Frosted(color, frost);
        float3 highlight = d4HighlightColor() * highlightFresnel;

        float death = d4DeathDarken(mat(DeathDarkenDuration), d4DeathDarkenHeld());
        float roughMap = lerp(d4Sample(roughness, uv0.xy).x, d4Sample(tex112, i.texcoord13().xy).x, variation);
        float aoMap = lerp(d4Sample(ao, uv.ao).x, d4Sample(tex120, i.texcoord17().xy).x, variation);

        D4ActorSurface s;
        s.albedo = d4DarkenAndHighlight(color, death, highlight);
        s.roughness = d4BloodiedRoughness(roughMap, blood) * d4WetRoughnessMonster(metalness, wet);
        s.metal = d4FrostedMetal(metalness, frost);
        s.ao = mat(AOMultiplier) * aoMap;
        s.viewNormal = nv;
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (hit.emission() + glow) +
                             ((mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier)) *
                                 d4BloodEmissionScale(blood)) /
                     d4Exposure(tex151, exposureSampler);
        s.visible = d4FadeKept(i);
        s.alpha = albedoMap.w * edgeMap;
        return s;
    }
};
