// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The mounts' lightning (`mount_opaque_lightning`): the mount surface whose lightning map
// (94) moves two bolts along its gradient, a sine falloff each; the bolts whiten the
// albedo and add to the emission, one of them read through a bump offset.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

/// Metal and albedo in TEXCOORD12, AO and the normal in 13, the dye mask and the emissive
/// map in 14, the lightning map in 15.
public struct MountLightning<O : IMountOpacity> : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 tangent = i.viewTangent();
        float4 objectPos = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float4 uvA = i.texcoord12(), uvB = i.texcoord13(), uvC = i.texcoord14();
        float2 uvLightning = i.texcoord15().xy;
        float vertexMask = i.texcoord11().z;

        // The bolts: the map's gradient moved, a sine falloff each; the second leads by 0.3.
        float move = (1.0 - sampleMap(tex94, uvLightning).z) + mat(LightningHorseMovement);
        // Pi one ulp high, as the game spells it.
        float pi = asfloat(0x40490FDCu);
        float sine1 = abs(sin(saturate(move + 0.300000012) * pi));
        float sine2 = abs(sin(saturate(move) * pi));
        float falloff1 = saturate((0.5 / mat(LightningHorseFalloff1)) * ((mat(LightningHorseFalloff1) * 2.0 - 1.0) + sine1));
        float falloff2 = saturate((0.5 / mat(LightningHorseFalloff2)) * ((mat(LightningHorseFalloff2) * 2.0 - 1.0) + sine2));

        float2 baseRaw = sampleMap(normal, uvB.zw).xy * 2.0;
        float2 baseXy = baseRaw - 1.0;
        float baseZ = normalZ(baseXy);
        float3 n = float3(baseXy, baseZ);
        float3x3 tbn = i.tangentFrame();
        float3 viewNormal = mul(n, tbn);

        float3 tanView = tangentView(-viewPos, geomNormal, tangent);
        float invLenView = rsqrt(dot(tanView, tanView));
        float2 uvBump = float2(((mat(BumpOffsetHeightRatio) * -1.5) * tanView.x) * invLenView + uv0.x,
                               ((mat(BumpOffsetHeightRatio) * 1.5) * tanView.y) * invLenView + uv0.y);
        float bolt2 = sampleMap(tex94, uvLightning).y * mat(LightningHorseIntensity2);
        float bolt1 = (sampleMap(tex94, uvBump).x * falloff1) * mat(LightningHorseIntensity1);
        float bolt = saturate(bolt1 + falloff2 * bolt2);

        float ao = sampleMap(ao, uvB.xy).x;
        float3 viewDir = normalize(-viewPos);
        float3 viewVec = normalize(viewDir);
        float gDotV = dot(viewVec, normalize(geomNormal));
        float height = actor::boundsHeight(objectPos);

        float4 albedoBase = sampleMap(albedo, uvA.zw);
        float3 albedoMap = lerp(albedoBase.xyz, 1.0, bolt * falloff2);
        actor::Dye dye = actor::Dye(uv0.xy, sampleMap(tex54, uvC.xy).x, albedoMap, sampleMap(roughness, uv0.xy).x);
        float metalness = mat(UsesDyeOpacityPackedTexture) > 0.5 ? dye.tex.z : sampleMap(metal, uvA.xy).x;

        float mask = sampleMap(tex86, mat(ZSwitchUVsetsEmissive) == UvSet.Second ? uv0.zw : uv0.xy).x;
        float emMap = actor::emissiveMap(uvC.zw, gDotV);
        float boltEmission = bolt1 + (bolt2 * 2.0) * falloff2;

        float glow = actor::rimGlow(normalize(viewNormal), height);
        float4 overrideColor = actor::overrideColor();
        float3 color = dye.over(albedoMap);
        color = lerp(color, overrideColor.xyz, overrideColor.w * glow);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        color = actor::vertexColorTinted(color, i) * wet.darkening(metalness);

        actor::Frost frost = actor::Frost(actor::surfaceState().y * actor::frostCover(vertexMask, ao, objectPos, uv0.xy));
        color = frost.albedo(color);
        float3 highlight = actor::highlight(gDotV);
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::bloodiness());

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = frost.roughness(dye.roughness * wet.smoothing(metalness));
        s.metal = frost.metal(metalness);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = mul(frost.normalFromRaw(baseRaw, baseXy, baseZ, objectPos), tbn);
        s.emission = mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (mat(EmissiveTextureMultiplier) * ((emMap + mat(EmissiveAddMultiplier) * boltEmission) + mask)) *
                                 mat(EmissiveMultiplier) +
                             glow) /
                     readExposure(tex151, exposureSampler);
        s.visible = fadeKept(i);
        s.alpha = O.alpha(albedoBase.w, i);
        return s;
    }
};
