// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The companions' cloth (`companion_opaque_alphatest_cloth`): the companion's surface
// with the override on the rim twice, the cloth's fuzzy sheen, and a flow map read at
// its origin along the vertex tangent frame.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// Metal and AO in TEXCOORD12, the emissive map and albedo in 13, the normal and the
/// emissive colour in 14.
public struct CompanionCloth : actor::IAnisoGraph
{
    public static float3 flow(Interpolants i)
    {
        float2 f = sampleMap(tex88, float2(0.0, 0.0)).xy * 2.0 - 1.0;
        return float3(f, mat(AnisoFlowMapStrength));
    }

    public static actor::Surface evaluate(Interpolants i)
    {
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 objectPos = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float vertexMask = i.texcoord11().z;

        float aoMap = sampleMap(ao, i.texcoord12().zw).x;
        actor::Frost frost = actor::Frost(actor::surfaceState().y * actor::frostCover(vertexMask, aoMap, objectPos, uv0.xy));

        // The base normal alone (the frost folds its unpacking's offset).
        float2 baseRaw = sampleMap(normal, i.texcoord14().xy).xy * 2.0;
        float2 baseXy = baseRaw - 1.0;
        float baseZ = normalZ(baseXy);
        float3x3 tbn = i.tangentFrame();
        float3 viewNormal = mul(float3(baseXy, baseZ), tbn);
        float3 frostNormal = frost.normalFromRaw(baseRaw, baseXy, baseZ, objectPos);
        float3 frostViewNormal = mul(frostNormal, tbn);
        float3 nfin = normalize(frostViewNormal);

        float3 viewDir = normalize(-viewPos);
        float3 viewVec = normalize(viewDir);
        float fresnel = actor::fresnel(dot(viewVec, normalize(viewNormal)), mat(FresnelDoubleSided), mat(FresnelPower), mat(FresnelSlope));
        float gDotV = dot(viewVec, normalize(geomNormal));
        float height = actor::boundsHeight(objectPos);

        float mask = sampleMap(tex86, mat(ZSwitchUVsetsEmissive) == UvSet.Second ? uv0.zw : uv0.xy).x;
        float emMap = actor::emissiveMap(i.texcoord13().xy, gDotV);
        float3 emColor = actor::emissiveColor(objectPos, i.texcoord14().zw, D4_MATTEX_EMISSIVE);

        float4 albedoMap = sampleMap(albedo, i.texcoord13().zw);
        float rough = sampleMap(roughness, uv0.xy).x;
        float metalMap = sampleMap(metal, i.texcoord12().xy).x;
        float lift = ((sampleMap(worldDyeMask, uv0.xy).x * fresnel) * mat(FresnelStrength)) * rough;
        float3 color = lerp(albedoMap.xyz, emColor, mat(EmissiveColorLerp) * mask + emMap);
        color = saturate((color * lift) * mat(CharacterFresnelToggle) + color);
        float glowBefore = actor::rimGlow(normalize(viewNormal), height);
        float4 over = actor::overrideColor();
        color = lerp(color, over.xyz, over.w * glowBefore);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        color = color * wet.darkening(metalMap);
        color = frost.albedo(color);
        float3 highlight = actor::highlight(gDotV);
        float glow = actor::rimGlow(nfin, height);
        float3 overlaid = lerp(actor::highlighted(color, highlight), over.xyz, over.w * glow);
        float3 fuzzy = actor::clothFuzz(overlaid, viewDir, nfin, mat(FuzzyShadingEffect), mat(FuzzyShadingPower));
        float roughWet = wet.smoothing(metalMap) * rough;

        actor::Surface s;
        s.roughness = frost.roughness(roughWet);
        s.metal = frost.metal(metalMap);
        s.albedo = lerp(fuzzy, overlaid, saturate((s.metal + 1.0) - sampleMap(tex108, uv0.xy).x));
        s.ao = mat(AOMultiplier) * aoMap;
        s.viewNormal = frostViewNormal;
        s.emission = mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (mat(EmissiveTextureMultiplier) * (emMap + mask)) * mat(EmissiveMultiplier) + glowBefore) /
                         readExposure(tex151, exposureSampler) +
                     glow;
        s.visible = fadeKept(i);
        s.alpha = albedoMap.w;
        return s;
    }
};
