// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The companions' and ambient creatures' surfaces (`companion_opaque`,
// `ambient_opaque` and their alpha tests): the monsters' frost and emission, without
// blood or the hit flash.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name
// The CBMatTex row of the emissive colour map's transform (the translator's, as read).
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// The ice's normal map (its xy, 0..1) laid over the tangent-space normal by the frost.
float3 companionFrostNormal(float3 normal, float2 ice, float frost)
{
    float2 iceN = ice * 2.0 - 1.0;
    float iceZ = normalZ(iceN);
    return float3(frost * ((ice.x * 0.400000006 - 0.200000003) - normal.x) + normal.x,
                  frost * ((ice.y * 0.400000006 - 0.200000003) - normal.y) + normal.y,
                  frost * (((iceZ - 1.0) * 0.200000003 + 1.0) - normal.z) + normal.z);
}

/// Metal and AO in TEXCOORD12, the emissive map and albedo in 13, the normal and the
/// emissive colour in 14; the fresnel mask (the world dye mask's slot) on the first UV.
public struct CompanionOpaque : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 objectPos = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float vertexMask = i.texcoord11().z;

        // Frost, as the monsters lay it.
        float aoMap = sampleMap(ao, i.texcoord12().zw).x;
        actor::Frost frost = actor::Frost(actor::surfaceState().y * actor::frostCover(vertexMask, aoMap, objectPos, uv0.xy));
        float2 ice = actor::iceTexel(objectPos);

        float2 baseXy = sampleMap(normal, i.texcoord14().xy).xy * 2.0 - 1.0;
        float baseZ = normalZ(baseXy);
        float3x3 tbn = i.tangentFrame();
        float3 viewNormal = mul(float3(baseXy, baseZ), tbn);
        float3 nvf = mul(companionFrostNormal(float3(baseXy, baseZ), ice, frost.cover), tbn);

        float3 viewVec = normalize(normalize(-viewPos));
        float fresnel = actor::fresnel(dot(viewVec, normalize(viewNormal)), mat(FresnelDoubleSided), mat(FresnelPower), mat(FresnelSlope));
        float gDotV = dot(viewVec, normalize(geomNormal));

        // Emission: the sharpened mask, the fresnel-weighted map and the colour.
        float mask = sampleMap(tex86, mat(ZSwitchUVsetsEmissive) == UvSet.Second ? uv0.zw : uv0.xy).x;
        float sharpened = actor::emissiveSharpen(mask);
        float emMap = actor::emissiveMap(i.texcoord13().xy, gDotV);
        float3 emColor = actor::emissiveColor(objectPos, i.texcoord14().zw, D4_MATTEX_EMISSIVE);

        float4 albedoMap = sampleMap(albedo, i.texcoord13().zw);
        float rough = sampleMap(roughness, uv0.xy).x;
        float metalMap = sampleMap(metal, i.texcoord12().xy).x;
        float lift = ((sampleMap(worldDyeMask, uv0.xy).x * fresnel) * mat(FresnelStrength)) * rough;
        float3 color = lerp(albedoMap.xyz, emColor, mat(EmissiveColorLerp) * sharpened + emMap);
        color = saturate((color * lift) * mat(CharacterFresnelToggle) + color);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        color = color * wet.darkening(metalMap);
        color = frost.albedo(color);
        float3 highlight = actor::highlight(gDotV);
        float glow = actor::rimGlow(normalize(nvf), actor::boundsHeight(objectPos));
        float4 over = actor::overrideColor();
        float roughWet = wet.smoothing(metalMap) * rough;

        actor::Surface s;
        s.albedo = lerp(actor::highlighted(color, highlight), over.xyz, over.w * glow);
        s.roughness = frost.roughness(roughWet);
        s.metal = frost.metal(metalMap);
        s.ao = mat(AOMultiplier) * aoMap;
        s.viewNormal = nvf;
        s.emission = mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (mat(EmissiveTextureMultiplier) * (emMap + sharpened)) * mat(EmissiveMultiplier)) /
                         readExposure(tex151, exposureSampler) +
                     glow;
        s.visible = fadeKept(i);
        s.alpha = albedoMap.w;
        return s;
    }
};

/// `ambient_opaque`: the vertex colour and the death darkening, no rim; the frost
/// follows the vertex mask alone, and the vertex fade rides the second colour.
public struct AmbientOpaque : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 tangent = i.viewTangent();
        float4 objectPos = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);

        float aoMap = sampleMap(ao, i.texcoord12().zw).x;
        float frostHigh = powExp2(saturate((saturate(i.texcoord11().z) + 0.25) * 2.0), 5.0);
        float frostCoarse = sampleMap(tex46, objectPos.xy * 14.0).x *
                            saturate(saturate(1.0 - powExp2(aoMap, 15.0)) * frostHigh + frostHigh);
        actor::Frost frost = actor::Frost(actor::surfaceState().y *
                      saturate((frostCoarse * sampleMap(tex46, mad(uv0.xy, 2.0, actor::frostScroll())).x) *
                               saturate(powExp2(actor::boundsAt(objectPos, 2) * 1.25, 10.0))));

        float3 viewVec = normalize(normalize(-viewPos));
        float gDotV = dot(viewVec, normalize(geomNormal));
        float mask = sampleMap(tex86, mat(ZSwitchUVsetsEmissive) == UvSet.Second ? uv0.zw : uv0.xy).x;
        float emMap = actor::emissiveMap(i.texcoord13().xy, gDotV);
        float3 emColor = actor::emissiveColor(objectPos, i.texcoord14().xy, D4_MATTEX_EMISSIVE);

        float4 albedoMap = sampleMap(albedo, i.texcoord13().zw);
        float metalMap = sampleMap(metal, i.texcoord12().xy).x;
        float3 color = lerp(albedoMap.xyz, emColor, mat(EmissiveColorLerp) * mask + emMap);
        color = actor::vertexColorTinted(color, i);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        color = color * wet.darkening(metalMap);
        color = frost.albedo(color);
        float death = actor::deathDarken(mat(DeathDarkenDuration), gActor[59].x);
        float3 highlight = actor::highlight(gDotV);

        float3 tbnB = cross(geomNormal, tangent.xyz) * tangent.w;
        float3 nf = companionFrostNormal(unpackNormal(sampleMap(normal, i.texcoord14().zw).xy), actor::iceTexel(objectPos), frost.cover);
        float roughWet = sampleMap(roughness, uv0.xy).x * wet.smoothing(metalMap);

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = frost.roughness(roughWet);
        s.metal = frost.metal(metalMap);
        s.ao = mat(AOMultiplier) * aoMap;
        s.viewNormal = mul(nf, float3x3(tangent.xyz, tbnB, geomNormal));
        s.emission = mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier)) /
                     readExposure(tex151, exposureSampler);
        s.visible = fadeKept(i);
        s.alpha = albedoMap.w;
        return s;
    }
};
