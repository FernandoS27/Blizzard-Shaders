// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The companions' cloth (`companion_opaque_alphatest_cloth`): the companion's surface
// with the override on the rim twice, the cloth's fuzzy sheen, and a flow map read at
// its origin along the vertex tangent frame.

#include "prelude.slangh"

struct CompanionClothUvs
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
/// emissive colour in 14.
public struct CompanionCloth : actor::IAnisoGraph
{
    public static float3 flow(Interpolants i)
    {
        float2 f = toSigned(sampleMap(flowMap, float2(0.0, 0.0)).xy);
        return float3(f, mat(AnisoFlowMapStrength));
    }

    public static actor::Surface evaluate(Interpolants i)
    {
        CompanionClothUvs uv = CompanionClothUvs(i);
        actor::Pixel px = actor::Pixel(i);
        float vertexMask = uv.vertexMask;

        float aoMap = sampleMap(ao, uv.ao).x;
        actor::Frost frost = actor::Frost(actor::surfaceState().y *
                                          actor::frostCover(vertexMask, aoMap, px.objectPos, px.uv0.xy));

        // The base normal alone (the frost folds its unpacking's offset).
        float2 baseRaw = sampleMap(normal, uv.normal).xy * 2.0;
        float2 baseXy = baseRaw - 1.0;
        float baseZ = normalZ(baseXy);
        float3 viewNormal = mul(float3(baseXy, baseZ), px.tbn);
        float3 frostNormal = frost.normalFromRaw(baseRaw, baseXy, baseZ, px.objectPos);
        float3 frostViewNormal = mul(frostNormal, px.tbn);
        float3 nfin = normalize(frostViewNormal);

        float fresnel = actor::fresnel(dot(px.viewVec, normalize(viewNormal)), mat(FresnelDoubleSided),
                                       mat(FresnelPower), mat(FresnelSlope));
        float height = actor::boundsHeight(px.objectPos);

        float mask = sampleMap(emissiveMaskMap, mat(ZSwitchUVsetsEmissive) == UvSet.Second ? px.uv0.zw : px.uv0.xy).x;
        float emMap = actor::emissiveMap(uv.emissive, px.gDotV);
        float3 emColor = actor::emissiveColor(px.objectPos, uv.emissiveColor, D4_MATTEX_EMISSIVE);

        float4 albedoMap = sampleMap(albedo, uv.albedo);
        float rough = sampleMap(roughness, px.uv0.xy).x;
        float metalMap = sampleMap(metal, uv.metal).x;
        float lift = ((sampleMap(worldDyeMask, px.uv0.xy).x * fresnel) * mat(FresnelStrength)) * rough;
        float3 color = lerp(albedoMap.xyz, emColor, mat(EmissiveColorLerp) * mask + emMap);
        color = saturate((color * lift) * mat(CharacterFresnelToggle) + color);
        float glowBefore = actor::rimGlow(normalize(viewNormal), height);
        float4 over = actor::overrideColor();
        color = lerp(color, over.xyz, over.w * glowBefore);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        color = color * wet.darkening(metalMap);
        color = frost.albedo(color);
        float3 highlight = actor::highlight(px.gDotV);
        float glow = actor::rimGlow(nfin, height);
        float3 overlaid = lerp(actor::highlighted(color, highlight), over.xyz, over.w * glow);
        float3 fuzzy = actor::clothFuzz(overlaid, px.viewDir, nfin, mat(FuzzyShadingEffect), mat(FuzzyShadingPower));
        float roughWet = wet.smoothing(metalMap) * rough;

        actor::Surface s;
        s.roughness = frost.roughness(roughWet);
        s.metal = frost.metal(metalMap);
        s.albedo = lerp(fuzzy, overlaid, saturate((s.metal + 1.0) - sampleMap(actor::clothMaskMap, px.uv0.xy).x));
        s.ao = mat(AOMultiplier) * aoMap;
        s.viewNormal = frostViewNormal;
        s.emission = actor::emitted(highlight, (mat(EmissiveTextureMultiplier) * (emMap + mask)) *
                                    mat(EmissiveMultiplier) + glowBefore) + glow;
        s.visible = fadeKept(i);
        s.alpha = albedoMap.w;
        return s;
    }
};
