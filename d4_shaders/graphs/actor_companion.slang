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
float3 companionFrostNormal(float3 normal, float2 ice, float frost)
{
    float2 iceN = ice * 2.0 - 1.0;
    float iceZ = d4NormalZ(iceN);
    return float3(frost * ((ice.x * 0.400000006 - 0.200000003) - normal.x) + normal.x,
                  frost * ((ice.y * 0.400000006 - 0.200000003) - normal.y) + normal.y,
                  frost * (((iceZ - 1.0) * 0.200000003 + 1.0) - normal.z) + normal.z);
}

/// Metal and AO in TEXCOORD12, the emissive map and albedo in 13, the normal and the
/// emissive colour in 14; the fresnel mask (the world dye mask's slot) on the first UV.
public struct CompanionOpaque : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float vertexMask = i.texcoord11().z;

        // Frost, as the monsters lay it.
        float aoMap = d4Sample(ao, i.texcoord12().zw).x;
        float frost = d4ActorSurfaceState().y * d4FrostCover(vertexMask, aoMap, obj, uv0.xy);
        float2 ice = d4IceTexel(obj);

        float2 nb = d4Sample(normal, i.texcoord14().xy).xy * 2.0 - 1.0;
        float zb = d4NormalZ(nb);
        float3x3 tbn = i.tangentFrame();
        float3 nv = mul(float3(nb, zb), tbn);
        float3 nvf = mul(companionFrostNormal(float3(nb, zb), ice, frost), tbn);

        float3 v = normalize(normalize(-p));
        float fresnel = d4ActorFresnel(dot(v, normalize(nv)), mat(FresnelDoubleSided), mat(FresnelPower), mat(FresnelSlope));
        float gDotV = dot(v, normalize(g));

        // Emission: the sharpened mask, the fresnel-weighted map and the colour.
        float mask = d4Sample(tex86, mat(ZSwitchUVsetsEmissive) == 1.0 ? uv0.zw : uv0.xy).x;
        float sharpened = d4EmissiveSharpen(mask);
        float emMap = d4ActorEmissiveMap(i.texcoord13().xy, gDotV);
        float3 emColor = d4ActorEmissiveColor(obj, i.texcoord14().zw, D4_MATTEX_EMISSIVE);

        float4 albedoMap = d4Sample(albedo, i.texcoord13().zw);
        float rough = d4Sample(roughness, uv0.xy).x;
        float metalMap = d4Sample(metal, i.texcoord12().xy).x;
        float lift = ((d4Sample(worldDyeMask, uv0.xy).x * fresnel) * mat(FresnelStrength)) * rough;
        float3 color = lerp(albedoMap.xyz, emColor, mat(EmissiveColorLerp) * sharpened + emMap);
        color = saturate((color * lift) * mat(CharacterFresnelToggle) + color);
        float wet = d4ActorWetness();
        color = color * d4WetDarken(metalMap, wet);
        color = d4Frosted(color, frost);
        float3 highlight = d4ActorHighlight(gDotV);
        float glow = d4ActorRimGlow(normalize(nvf), d4BoundsHeight(obj));
        float4 over = d4ActorOverrideColor();
        float roughWet = d4WetRoughness(metalMap, wet) * rough;

        D4ActorSurface s;
        s.albedo = lerp(d4Highlighted(color, highlight), over.xyz, over.w * glow);
        s.roughness = d4FrostedRoughness(roughWet, frost);
        s.metal = d4FrostedMetal(metalMap, frost);
        s.ao = mat(AOMultiplier) * aoMap;
        s.viewNormal = nvf;
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (mat(EmissiveTextureMultiplier) * (emMap + sharpened)) * mat(EmissiveMultiplier)) /
                         d4Exposure(tex151, exposureSampler) +
                     glow;
        s.visible = d4FadeKept(i);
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
        float frostHigh = d4Pow(saturate((saturate(i.texcoord11().z) + 0.25) * 2.0), 5.0);
        float frostCoarse = d4Sample(tex46, obj.xy * 14.0).x *
                            saturate(saturate(1.0 - d4Pow(aoMap, 15.0)) * frostHigh + frostHigh);
        float frost = d4ActorSurfaceState().y *
                      saturate((frostCoarse * d4Sample(tex46, mad(uv0.xy, 2.0, d4FrostScroll())).x) *
                               saturate(d4Pow(d4BoundsAt(obj, 2) * 1.25, 10.0)));

        float3 v = normalize(normalize(-p));
        float gDotV = dot(v, normalize(g));
        float mask = d4Sample(tex86, mat(ZSwitchUVsetsEmissive) == 1.0 ? uv0.zw : uv0.xy).x;
        float emMap = d4ActorEmissiveMap(i.texcoord13().xy, gDotV);
        float3 emColor = d4ActorEmissiveColor(obj, i.texcoord14().xy, D4_MATTEX_EMISSIVE);

        float4 albedoMap = d4Sample(albedo, i.texcoord13().zw);
        float metalMap = d4Sample(metal, i.texcoord12().xy).x;
        float3 color = lerp(albedoMap.xyz, emColor, mat(EmissiveColorLerp) * mask + emMap);
        color = d4VertexColorTinted(color, i);
        float wet = d4ActorWetness();
        color = color * d4WetDarken(metalMap, wet);
        color = d4Frosted(color, frost);
        float death = d4DeathDarken(mat(DeathDarkenDuration), gActor[59].x);
        float3 highlight = d4ActorHighlight(gDotV);

        float3 tbnB = cross(g, t.xyz) * t.w;
        float3 nf = companionFrostNormal(d4UnpackNormal(d4Sample(normal, i.texcoord14().zw).xy), d4IceTexel(obj), frost);
        float roughWet = d4Sample(roughness, uv0.xy).x * d4WetRoughness(metalMap, wet);

        D4ActorSurface s;
        s.albedo = d4DarkenAndHighlight(color, death, highlight);
        s.roughness = d4FrostedRoughness(roughWet, frost);
        s.metal = d4FrostedMetal(metalMap, frost);
        s.ao = mat(AOMultiplier) * aoMap;
        s.viewNormal = mul(nf, float3x3(t.xyz, tbnB, g));
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier)) /
                     d4Exposure(tex151, exposureSampler);
        s.visible = d4FadeKept(i);
        s.alpha = albedoMap.w;
        return s;
    }
};
