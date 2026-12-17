// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The companions' and ambient creatures' surfaces (`companion_opaque`,
// `ambient_opaque` and their alpha tests): the monsters' frost and emission, without
// blood or the hit flash.

#include "prelude.slangh"
/// The ice's normal map (its xy, 0..1) laid over the tangent-space normal by the frost.
float3 companionFrostNormal(float3 normal, float2 ice, float frost)
{
    float2 iceN = toSigned(ice);
    float iceZ = normalZ(iceN);
    return float3(frost * ((ice.x * kIceNormalSpread - kIceNormalHalf) - normal.x) + normal.x,
                  frost * ((ice.y * kIceNormalSpread - kIceNormalHalf) - normal.y) + normal.y,
                  frost * (((iceZ - 1.0) * kIceNormalDepth + 1.0) - normal.z) + normal.z);
}

struct CompanionOpaqueUvs
{
    float vertexMask;
    float2 metal, ao, emissive, albedo, normal, emissiveColor;
    [ForceInline] __init(Interpolants i)
    {
        vertexMask = i.texcoord11().z;
        split(i.texcoord12(), metal, ao);
        split(i.texcoord13(), emissive, albedo);
        split(i.texcoord14(), normal, emissiveColor);
    }
};

/// Metal and AO in TEXCOORD12, the emissive map and albedo in 13, the normal and the
/// emissive colour in 14; the fresnel mask (the world dye mask's slot) on the first UV.
public struct CompanionOpaque : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        CompanionOpaqueUvs uv = CompanionOpaqueUvs(i);
        actor::Pixel px = actor::Pixel(i);
        float vertexMask = uv.vertexMask;

        // Frost, as the monsters lay it.
        float aoMap = sampleMap(ao, uv.ao).x;
        actor::Frost frost = actor::Frost(actor::surfaceState().y *
                                          actor::frostCover(vertexMask, aoMap, px.objectPos, px.uv0.xy));
        float2 ice = actor::iceTexel(px.objectPos);

        float2 baseXy = toSigned(sampleMap(normal, uv.normal).xy);
        float baseZ = normalZ(baseXy);
        float3 viewNormal = mul(float3(baseXy, baseZ), px.tbn);
        float3 nvf = mul(companionFrostNormal(float3(baseXy, baseZ), ice, frost.cover), px.tbn);

        float fresnel = actor::fresnel(dot(px.viewVec, normalize(viewNormal)), mat(FresnelDoubleSided),
                                       mat(FresnelPower), mat(FresnelSlope));

        // Emission: the sharpened mask, the fresnel-weighted map and the colour.
        float mask = sampleMap(emissiveMaskMap, mat(ZSwitchUVsetsEmissive) == UvSet.Second ? px.uv0.zw : px.uv0.xy).x;
        float sharpened = actor::emissiveSharpen(mask);
        float emMap = actor::emissiveMap(uv.emissive, px.gDotV);
        float3 emColor = actor::emissiveColor(px.objectPos, uv.emissiveColor, D4_MATTEX_EMISSIVE);

        float4 albedoMap = sampleMap(albedo, uv.albedo);
        float rough = sampleMap(roughness, px.uv0.xy).x;
        float metalMap = sampleMap(metal, uv.metal).x;
        float lift = ((sampleMap(worldDyeMask, px.uv0.xy).x * fresnel) * mat(FresnelStrength)) * rough;
        float3 color = lerp(albedoMap.xyz, emColor, mat(EmissiveColorLerp) * sharpened + emMap);
        color = saturate((color * lift) * mat(CharacterFresnelToggle) + color);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        color = color * wet.darkening(metalMap);
        color = frost.albedo(color);
        float3 highlight = actor::highlight(px.gDotV);
        actor::Rim rim = actor::Rim(px.glow(nvf));
        float roughWet = wet.smoothing(metalMap) * rough;

        actor::Surface s;
        s.albedo = rim.over(actor::highlighted(color, highlight));
        s.roughness = frost.roughness(roughWet);
        s.metal = frost.metal(metalMap);
        s.ao = mat(AOMultiplier) * aoMap;
        s.viewNormal = nvf;
        s.emission = actor::emitted(highlight, (mat(EmissiveTextureMultiplier) * (emMap + sharpened)) *
                                    mat(EmissiveMultiplier)) + rim.glow;
        s.visible = fadeKept(i);
        s.alpha = albedoMap.w;
        return s;
    }
};

struct AmbientOpaqueUvs
{
    float vertexMask;
    float2 metal, ao, emissive, albedo, emissiveColor, normal;
    [ForceInline] __init(Interpolants i)
    {
        vertexMask = i.texcoord11().z;
        split(i.texcoord12(), metal, ao);
        split(i.texcoord13(), emissive, albedo);
        split(i.texcoord14(), emissiveColor, normal);
    }
};

/// `ambient_opaque`: the vertex colour and the death darkening, no rim; the frost
/// follows the vertex mask alone, and the vertex fade rides the second colour.
public struct AmbientOpaque : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        AmbientOpaqueUvs uv = AmbientOpaqueUvs(i);
        actor::Pixel px = actor::Pixel(i);
        float4 tangent = i.viewTangent();

        float aoMap = sampleMap(ao, uv.ao).x;
        float frostHigh = powExp2(saturate((saturate(uv.vertexMask) + kHairFrostRaise) * 2.0), kFrostHighPower);
        float frostCoarse = sampleMap(actor::frostNoiseMap, px.objectPos.xy * kHairFrostTiling).x *
                            saturate(saturate(1.0 - powExp2(aoMap, kFrostCavityPower)) * frostHigh + frostHigh);
        actor::Frost frost = actor::Frost(actor::surfaceState().y *
                                          saturate((frostCoarse *
                                                    sampleMap(actor::frostNoiseMap,
                                                              mad(px.uv0.xy, 2.0, actor::frostScroll())).x) *
                                                   saturate(powExp2(actor::boundsAt(px.objectPos, 2) *
                                                                    kFrostHeightScale, kFrostHeightPower))));

        float mask = sampleMap(emissiveMaskMap, mat(ZSwitchUVsetsEmissive) == UvSet.Second ? px.uv0.zw : px.uv0.xy).x;
        float emMap = actor::emissiveMap(uv.emissive, px.gDotV);
        float3 emColor = actor::emissiveColor(px.objectPos, uv.emissiveColor, D4_MATTEX_EMISSIVE);

        float4 albedoMap = sampleMap(albedo, uv.albedo);
        float metalMap = sampleMap(metal, uv.metal).x;
        float3 color = lerp(albedoMap.xyz, emColor, mat(EmissiveColorLerp) * mask + emMap);
        color = actor::vertexColorTinted(color, i);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        color = color * wet.darkening(metalMap);
        color = frost.albedo(color);
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::deathHold());
        float3 highlight = actor::highlight(px.gDotV);

        float3 tbnB = cross(px.geomNormal, tangent.xyz) * tangent.w;
        float3 nf = companionFrostNormal(unpackNormal(sampleMap(normal, uv.normal).xy),
                                         actor::iceTexel(px.objectPos), frost.cover);
        float roughWet = sampleMap(roughness, px.uv0.xy).x * wet.smoothing(metalMap);

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = frost.roughness(roughWet);
        s.metal = frost.metal(metalMap);
        s.ao = mat(AOMultiplier) * aoMap;
        s.viewNormal = mul(nf, float3x3(tangent.xyz, tbnB, px.geomNormal));
        s.emission = actor::emitted(highlight, (mat(EmissiveTextureMultiplier) * (mask + emMap)) *
                                    mat(EmissiveMultiplier));
        s.visible = fadeKept(i);
        s.alpha = albedoMap.w;
        return s;
    }
};
