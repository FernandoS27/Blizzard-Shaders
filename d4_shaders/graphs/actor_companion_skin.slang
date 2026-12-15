// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The companions' skin (`companion_opaque_skin` and its alpha test): the companion's
// emission and frost, the frost kept off the subsurface mask, on the monster skin's UVs.

implementing d4_shaders;

#define mat(name) D4_MAT_##name
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// CompanionOpaque without the fresnel lift or the sharpened mask; the override colour
/// is laid before the wetness and the rim glow lights the emission.
public struct CompanionSkin : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        MonsterUvs uv = MonsterLayoutSkin.uvs(i);
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 t = i.viewTangent();
        float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float vertexMask = i.texcoord11().z;

        float2 t2 = d4Sample(normal, uv.normal).xy * 2.0;
        float2 nb = t2 - 1.0;
        float zb = sqrt(max(1.0 - nb.x * nb.x - nb.y * nb.y, 0.0));
        float3 bitangent = cross(g, t.xyz) * t.w;
        float3x3 tbn = float3x3(t.xyz, bitangent, g);
        float3 nv = mul(float3(nb, zb), tbn);
        float glow = d4ActorRimGlow(normalize(nv), d4BoundsHeight(obj));

        float3 v = normalize(normalize(-p));
        float gDotV = dot(v, normalize(g));
        float emFresnel = d4ActorFresnel(gDotV, mat(FresnelDoubleSided), mat(FresnelPowerEmissive), mat(FresnelSlopeEmissive));
        float mask = d4Sample(tex86, mat(ZSwitchUVsetsEmissive) == 1.0 ? uv0.zw : uv0.xy).x;
        float emMap = d4Sample(tex201, uv.emissive).x *
                      (mat(FresnelInverseEmissive) * (emFresnel * -2.0 + 1.0) + emFresnel);
        float2 uvColor = mat(EmissiveColorTextureUV) == 1.0 ? float2(d4BoundsAngle(obj), 1.0 - d4BoundsAt(obj, 2))
                                                            : uv.emissiveColor;
        float3 emColor = mat(EmissiveColorSource) == 1.0 ? d4Sample(tex11, d4MatTexTransform(D4_MATTEX_EMISSIVE, uvColor)).xyz
                                                         : mat(EmissiveColor).xyz;
        float4 albedoMap = d4Sample(albedo, uv.albedo);
        float3 color = lerp(albedoMap.xyz, emColor, mat(EmissiveColorLerp) * mask + emMap);
        float4 over = d4ActorOverrideColor();
        color = lerp(color, over.xyz, over.w * glow);

        // Frost, as the companion's, held off where the subsurface mask is set.
        float aoMap = d4Sample(ao, uv.ao).x;
        float frostLow = saturate((vertexMask - 0.100000001) * 2.0);
        float frostHigh = exp2(log2(saturate((saturate(vertexMask) - 0.349999994) * 2.0)) * 5.0);
        float frostFine = frostLow * d4Sample(tex46, obj.xy * 1.25).x;
        float frostCoarse = d4Sample(tex46, obj.xy * 2.5).x *
                            saturate(saturate(1.0 - exp2(log2(aoMap) * 15.0)) * frostHigh + frostHigh);
        float frostBase = d4Sample(tex46, mad(uv0.xy, 2.0, d4FrostScroll())).x;
        float frost = (saturate(frostBase * (frostCoarse + frostLow * 0.699999988 * (frostFine * frostFine)) *
                                saturate(exp2(log2(d4BoundsAt(obj, 2) * 1.25) * 10.0))) *
                       (1.0 - d4Sample(tex145, uv.subsurface).x)) *
                      d4ActorSurfaceState().y;
        float2 ice = d4Sample(tex49, obj.xy * 3.0).xy;
        float2 iceN = ice * 2.0 - 1.0;
        float iceZ = sqrt(max(1.0 - iceN.x * iceN.x - iceN.y * iceN.y, 0.0));
        float3 nf = float3(frost * ((0.800000012 - t2.x) + ice.x * 0.400000006) + nb.x,
                           frost * ((0.800000012 - t2.y) + ice.y * 0.400000006) + nb.y,
                           frost * ((1.0 - zb) + (iceZ - 1.0) * 0.200000003) + zb);

        float metalMap = d4Sample(metal, uv.metal).x;
        float wet = saturate(d4ActorSurfaceState().x + mat(WetnessBias));
        color = color * ((saturate(0.600000024 - metalMap * 0.180000007) * -0.649999976) * wet + 1.0);
        color = lerp(color, float3(0.267358005, 0.363604009, 0.388909996), frost);
        float3 highlight = d4HighlightColor() * exp2(log2(1.0 - gDotV) * mat(ChrHighlightFresnelPower));
        float roughWet = d4Sample(roughness, uv0.xy).x * (wet * (metalMap * 0.108000003 - 0.360000014) + 1.0);
        float metalSat = saturate(metalMap * 1.20000005);

        D4ActorSurface s;
        s.albedo = mad(0.25, highlight, color);
        s.roughness = lerp(roughWet, 0.800000012, frost);
        s.metal = metalSat - metalSat * frost;
        s.ao = mat(AOMultiplier) * aoMap;
        s.viewNormal = mul(nf, tbn);
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (mat(EmissiveTextureMultiplier) * (emMap + mask)) * mat(EmissiveMultiplier) + glow) /
                     d4Exposure(tex151, exposureSampler);
        s.visible = i.color0().x >= d4DitherThreshold(i.position().xy);
        s.alpha = albedoMap.w;
        return s;
    }
};
