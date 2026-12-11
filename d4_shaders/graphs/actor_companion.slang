// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The companions' and ambient creatures' surfaces (`companion_opaque`,
// `ambient_opaque` and their alpha tests): the monsters' frost and emission, without
// blood or the hit flash.

implementing d4_shaders;

#define mat(name) D4_MAT_##name
// The CBMatTex row of the emissive colour map's transform (the translator's, as read).
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// The ice's normal map (its xy, 0..1) laid over the tangent-space normal by the frost.
float3 companionFrostNormal(float3 n, float2 ice, float frost)
{
    float2 iceN = ice * 2.0 - 1.0;
    float iceZ = sqrt(max(1.0 - iceN.x * iceN.x - iceN.y * iceN.y, 0.0));
    return float3(frost * ((ice.x * 0.400000006 - 0.200000003) - n.x) + n.x,
                  frost * ((ice.y * 0.400000006 - 0.200000003) - n.y) + n.y,
                  frost * (((iceZ - 1.0) * 0.200000003 + 1.0) - n.z) + n.z);
}

/// Metal and AO in TEXCOORD12, the emissive map and albedo in 13, the normal and the
/// emissive colour in 14; the fresnel mask (the world dye mask's slot) on the first UV.
public struct CompanionOpaque : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 t = i.viewTangent();
        float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float vertexMask = i.texcoord11().z;

        // Frost, as the monsters lay it.
        float aoMap = d4Sample(ao, i.texcoord12().zw).x;
        float frostLow = saturate((vertexMask - 0.100000001) * 2.0);
        float frostHigh = exp2(log2(saturate((saturate(vertexMask) - 0.349999994) * 2.0)) * 5.0);
        float frostFine = frostLow * d4Sample(tex46, obj.xy * 1.25).x;
        float frostCoarse = d4Sample(tex46, obj.xy * 2.5).x *
                            saturate(saturate(1.0 - exp2(log2(aoMap) * 15.0)) * frostHigh + frostHigh);
        float frostBase = d4Sample(tex46, mad(uv0.xy, 2.0, d4FrostScroll())).x;
        float frost = d4ActorSurfaceState().y *
                      saturate(frostBase * (frostCoarse + frostLow * 0.699999988 * (frostFine * frostFine)) *
                               saturate(exp2(log2(d4BoundsAt(obj, 2) * 1.25) * 10.0)));
        float2 ice = d4Sample(tex49, obj.xy * 3.0).xy;

        float2 nb = d4Sample(normal, i.texcoord14().xy).xy * 2.0 - 1.0;
        float zb = sqrt(max(1.0 - nb.x * nb.x - nb.y * nb.y, 0.0));
        float3 bitangent = cross(g, t.xyz) * t.w;
        float3x3 tbn = float3x3(t.xyz, bitangent, g);
        float3 nv = mul(float3(nb, zb), tbn);
        float3 nvf = mul(companionFrostNormal(float3(nb, zb), ice, frost), tbn);

        float3 v = normalize(normalize(-p));
        float fresnel = d4ActorFresnel(dot(v, normalize(nv)), mat(FresnelDoubleSided), mat(FresnelPower), mat(FresnelSlope));
        float gDotV = dot(v, normalize(g));
        float emFresnel = d4ActorFresnel(gDotV, mat(FresnelDoubleSided), mat(FresnelPowerEmissive), mat(FresnelSlopeEmissive));

        // Emission: the sharpened mask, the fresnel-weighted map and the colour.
        float mask = d4Sample(tex86, mat(ZSwitchUVsetsEmissive) == 1.0 ? uv0.zw : uv0.xy).x;
        float sharpen = min(mat(EmissiveSharpenMiddleValue), mat(EmissiveSharpenWidth));
        float sharpened = mat(UseSharpen) > 0.5 ? saturate(((sharpen - mat(EmissiveSharpenMiddleValue)) + mask) / (sharpen * 2.0))
                                                : mask;
        float emMap = d4Sample(tex201, i.texcoord13().xy).x *
                      (mat(FresnelInverseEmissive) * (emFresnel * -2.0 + 1.0) + emFresnel);
        float2 uvColor = mat(EmissiveColorTextureUV) == 1.0 ? float2(d4BoundsAngle(obj), 1.0 - d4BoundsAt(obj, 2))
                                                            : i.texcoord14().zw;
        float3 emColor = mat(EmissiveColorSource) == 1.0 ? d4Sample(tex11, d4MatTexTransform(D4_MATTEX_EMISSIVE, uvColor)).xyz
                                                         : mat(EmissiveColor).xyz;

        float4 albedoMap = d4Sample(albedo, i.texcoord13().zw);
        float rough = d4Sample(roughness, uv0.xy).x;
        float metalMap = d4Sample(metal, i.texcoord12().xy).x;
        float lift = ((d4Sample(worldDyeMask, uv0.xy).x * fresnel) * mat(FresnelStrength)) * rough;
        float3 color = lerp(albedoMap.xyz, emColor, mat(EmissiveColorLerp) * sharpened + emMap);
        color = saturate((color * lift) * mat(CharacterFresnelToggle) + color);
        float wet = saturate(d4ActorSurfaceState().x + mat(WetnessBias));
        color = color * ((saturate(0.800000012 - metalMap * 0.24000001) * -0.649999976) * wet + 1.0);
        color = lerp(color, float3(0.267358005, 0.363604009, 0.388909996), frost);
        float3 highlight = d4HighlightColor() * exp2(log2(1.0 - gDotV) * mat(ChrHighlightFresnelPower));
        float glow = d4ActorRimGlow(normalize(nvf), d4BoundsHeight(obj));
        float4 over = d4ActorOverrideColor();
        float roughWet = (wet * (metalMap * 0.0840000138 - 0.280000031) + 1.0) * rough;
        float metalSat = saturate(metalMap * 1.20000005);

        D4ActorSurface s;
        s.albedo = lerp(mad(0.25, highlight, color), over.xyz, over.w * glow);
        s.roughness = lerp(roughWet, 0.800000012, frost);
        s.metal = metalSat - metalSat * frost;
        s.ao = mat(AOMultiplier) * aoMap;
        s.viewNormal = nvf;
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (mat(EmissiveTextureMultiplier) * (emMap + sharpened)) * mat(EmissiveMultiplier)) /
                         d4Exposure(tex151, exposureSampler) +
                     glow;
        s.visible = i.color0().x >= d4DitherThreshold(i.position().xy);
        s.alpha = albedoMap.w;
        return s;
    }
};

/// `ambient_opaque`: the vertex colour and the death darkening, no rim; the frost
/// follows the vertex mask alone, and the vertex fade rides the second colour.
public struct AmbientOpaque : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 t = i.viewTangent();
        float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);

        float aoMap = d4Sample(ao, i.texcoord12().zw).x;
        float frostHigh = exp2(log2(saturate((saturate(i.texcoord11().z) + 0.25) * 2.0)) * 5.0);
        float frostCoarse = d4Sample(tex46, obj.xy * 14.0).x *
                            saturate(saturate(1.0 - exp2(log2(aoMap) * 15.0)) * frostHigh + frostHigh);
        float frost = d4ActorSurfaceState().y *
                      saturate((frostCoarse * d4Sample(tex46, mad(uv0.xy, 2.0, d4FrostScroll())).x) *
                               saturate(exp2(log2(d4BoundsAt(obj, 2) * 1.25) * 10.0)));

        float3 v = normalize(normalize(-p));
        float gDotV = dot(v, normalize(g));
        float emFresnel = d4ActorFresnel(gDotV, mat(FresnelDoubleSided), mat(FresnelPowerEmissive), mat(FresnelSlopeEmissive));
        float mask = d4Sample(tex86, mat(ZSwitchUVsetsEmissive) == 1.0 ? uv0.zw : uv0.xy).x;
        float emMap = d4Sample(tex201, i.texcoord13().xy).x *
                      (mat(FresnelInverseEmissive) * (emFresnel * -2.0 + 1.0) + emFresnel);
        float2 uvColor = mat(EmissiveColorTextureUV) == 1.0 ? float2(d4BoundsAngle(obj), 1.0 - d4BoundsAt(obj, 2))
                                                            : i.texcoord14().xy;
        float3 emColor = mat(EmissiveColorSource) == 1.0 ? d4Sample(tex11, d4MatTexTransform(D4_MATTEX_EMISSIVE, uvColor)).xyz
                                                         : mat(EmissiveColor).xyz;

        float4 albedoMap = d4Sample(albedo, i.texcoord13().zw);
        float metalMap = d4Sample(metal, i.texcoord12().xy).x;
        float3 color = lerp(albedoMap.xyz, emColor, mat(EmissiveColorLerp) * mask + emMap);
        if (mat(UseVertexColor) > 0.5)
            color = (mat(VertexColorInfluence) * (i.color0().xyz - 1.0) + 1.0) * color;
        float wet = saturate(d4ActorSurfaceState().x + mat(WetnessBias));
        color = color * ((saturate(0.800000012 - metalMap * 0.24000001) * -0.649999976) * wet + 1.0);
        color = lerp(color, float3(0.267358005, 0.363604009, 0.388909996), frost);
        float death = d4DeathDarken(mat(DeathDarkenDuration), gActor[59].x);
        float3 highlight = d4HighlightColor() * exp2(log2(1.0 - gDotV) * mat(ChrHighlightFresnelPower));

        float2 nb = d4Sample(normal, i.texcoord14().zw).xy * 2.0 - 1.0;
        float zb = sqrt(max(1.0 - nb.x * nb.x - nb.y * nb.y, 0.0));
        float3 tbnB = cross(g, t.xyz) * t.w;
        float3 nf = companionFrostNormal(float3(nb, zb), d4Sample(tex49, obj.xy * 3.0).xy, frost);
        float roughWet = d4Sample(roughness, uv0.xy).x * (wet * (metalMap * 0.0840000138 - 0.280000031) + 1.0);
        float metalSat = saturate(metalMap * 1.20000005);

        D4ActorSurface s;
        s.albedo = mad(0.25, highlight, lerp(color, mat(DeathDarkenMultiplier) * color, death));
        s.roughness = lerp(roughWet, 0.800000012, frost);
        s.metal = metalSat - metalSat * frost;
        s.ao = mat(AOMultiplier) * aoMap;
        s.viewNormal = mul(nf, float3x3(t.xyz, tbnB, g));
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier)) /
                     d4Exposure(tex151, exposureSampler);
        s.visible = i.color1().x >= d4DitherThreshold(i.position().xy);
        s.alpha = albedoMap.w;
        return s;
    }
};
