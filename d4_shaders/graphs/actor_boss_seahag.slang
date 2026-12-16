// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `boss_seahagDeathSkin_opaque_skin_dissolveWipe`: the sea hag's dead skin. A distorted
// noise (two scrolls of one map, times a mask) blends a second, noisy surface over the
// skin: its normals, colour, metal, roughness and emission. Its UVs are a UV set or a
// cylinder around the bounds along an axis of the material's choice. The skin glows
// toward a colour on its emissive mask and darkens away from a fresnel rim; frost
// spares the subsurface. A wipe map with a floor cuts the alpha.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name
// The CBMatTex row of the distortion map's transform (the translator's, as read).
#ifndef D4_MATTEX_SEAHAG_DISTORTION
#define D4_MATTEX_SEAHAG_DISTORTION 0
#endif

/// The angle around the bounds' axis and the height along it, with the axes turned so
/// that @p axis's (0 z, 1 x, 2 y) is the cylinder's.
float2 seahagCylinder(float4 obj, float axis, bool invert)
{
    float3 objTurned = axis == 1.0 ? obj.zxy
                     : axis == 2.0 ? obj.yzx
                     : obj.xyz;
    float3 boundsMax = axis == 1.0 ? actor::boundsMax().zxy
                     : axis == 2.0 ? actor::boundsMax().yzx
                     : actor::boundsMax().xyz;
    float3 boundsMin = axis == 1.0 ? actor::boundsMin().zxy
                     : axis == 2.0 ? actor::boundsMin().yzx
                     : actor::boundsMin().xyz;
    float3 unitPos = ((invert ? -objTurned : objTurned) - boundsMin) / (boundsMax - boundsMin);
    return float2(angleTurns(unitPos.y * 2.0 - 1.0, unitPos.x * 2.0 - 1.0), 1.0 - unitPos.z);
}

/// The translucency in TEXCOORD14's xy, the subsurface mask in 17's zw.
public struct SeahagLayout : IMonsterLayout
{
    public static MonsterUvs uvs(Interpolants i)
    {
        MonsterUvs u = (MonsterUvs)0;
        u.translucency = i.texcoord14().xy;
        u.subsurface = i.texcoord17().zw;
        return u;
    }
};

public struct BossSeahagDeathSkin : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 objectPos = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float2 uvLayer = i.texcoord15().xy;
        float vertexMask = i.texcoord11().z;

        // The noise layer's UVs: a UV set or the bounds' cylinder, pushed by the distortion.
        float type = mat(ChrNoiseUVType);
        float2 uvDistort = type == LayerUv.First ? uv0.xy
                         : type == LayerUv.Second ? uv0.zw
                         : type == LayerUv.BoundsCylinder ? actor::boundsCylinderUv(objectPos)
                         : uv0.xy;
        float2 distortXy = sampleMapWith(tex105, dissolveNoiseSampler,
                                        matTexTransform(D4_MATTEX_SEAHAG_DISTORTION, uvDistort)).xy * 2.0 - 1.0;
        float2 cylinder = seahagCylinder(objectPos, mat(CylindricalUVProjectionDirection), mat(InvertCylindricalUVs) > 0.5);
        float2 uvOffset = float2(mat(UVDistortion1UStrength) * distortXy.x, mat(UVDistortion1VStrength) * distortXy.y) *
                          mat(UVDistortionGlobalStrength);
        float2 uvNoise = type == LayerUv.First ? i.texcoord16().xy
                       : type == LayerUv.Second ? i.texcoord16().zw
                       : type == LayerUv.BoundsCylinder ? cylinder
                       : float2(0.0, 0.0);
        float noise = ((sampleMapWith(tex97, dissolveNoiseSampler, uvNoise + uvOffset).x * mat(NoiseMultiplyContrastFactor)) *
                       sampleMapWith(tex97, dissolveNoiseSampler, uvOffset + uvLayer).x) *
                      sampleMap(tex93, i.texcoord18().zw).x;

        // Normal: the layer's two normals blended, over the skin's map where the noise is.
        float2 layerXy = sampleMap(tex52, uvLayer).xy * 2.0 - 1.0;
        float layerZ = normalZ(layerXy);
        float2 noiseXy = sampleMap(tex52, uvNoise).xy * 2.0 - 1.0;
        float noiseZ = normalZ(noiseXy);
        float3 layerN = normalize(float3(noiseXy.x * layerZ + noiseZ * layerXy.x, noiseXy.y * layerZ + noiseZ * layerXy.y,
                                         noiseZ * layerZ));
        float2 skinXy = sampleMap(normal, i.texcoord13().zw).xy * 2.0 - 1.0;
        float skinZ = normalZ(skinXy);
        float3 skinN = float3(skinXy, skinZ);
        float3 n = lerp(skinN, normalize(float3(skinXy.x * layerN.z + layerN.x * skinZ, skinXy.y * layerN.z + layerN.y * skinZ,
                                                skinZ * layerN.z)), noise);

        float3x3 tbn = i.tangentFrame();
        float3 viewNormal = mul(n, tbn);
        float3 viewDir = normalize(-viewPos);
        float3 viewVec = normalize(viewDir);
        float gDotV = dot(viewVec, normalize(geomNormal));

        float flash = actor::hitFlashFresnel(viewNormal, geomNormal, viewDir);

        // The rim: the fresnel off the skin's own normal, inverted where the material says.
        float rim = actor::fresnel(dot(viewVec, normalize(mul(skinN, tbn))), mat(FresnelDoubleSided), mat(FresnelPower),
                                   mat(FresnelSlope));
        rim = invertBy(rim, asSwitch(mat(FresnelInverse)));

        // Albedo: the skin away from the rim and its dark parts fades to its translucency
        // map's tint, glows toward the colour on the emissive mask, then the layer's noisy
        // colour where the noise is.
        float3 tint = sampleMap(tex104, i.texcoord14().xy).xyz;
        float lit = saturate(saturate(1.0 - lumaRec709(tint) * 60.0) + rim);
        float4 albedoMap = sampleMap(albedo, i.texcoord13().xy);
        float glowMask = mat(EmissiveMultiplier) * sampleMap(tex86, i.texcoord18().xy).x;
        float3 color = lerp(tint * 0.0500000007, albedoMap.xyz, lit);
        color = lerp(color, mat(ColorGlowColor).xyz, saturate(glowMask));
        float3 noiseColor = sampleMap(tex43, uvLayer).xyz * mat(ColorNoiseMultiplier) * sampleMap(tex45, uvNoise).xyz;
        color = lerp(color, noiseColor, noise);

        actor::HitFlash hit = actor::HitFlash(flash, viewPos);
        color = hit.over(color);

        float metalness = lerp(sampleMap(metal, i.texcoord12().zw).x, mat(Metalness), noise);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Monster);
        color = color * wet.darkening(metalness);

        // Frost: an ice tint where the frozen state and the vertex mask allow, off the subsurface.
        float subsurface = sampleMap(tex145, i.texcoord17().zw).x;
        float frostLow = saturate((vertexMask - 0.100000001) * 2.0);
        float frostHigh = powExp2(saturate((saturate(vertexMask) - 0.349999994) * 2.0), 5.0);
        float frostFine = frostLow * sampleMap(tex46, objectPos.xy * 1.25).x;
        float frostCoarse = sampleMap(tex46, objectPos.xy * 2.5).x * saturate(frostHigh);
        float frostBase = sampleMap(tex46, mad(uv0.xy, 2.0, actor::frostScroll())).x;
        actor::Frost frost = actor::Frost((saturate(frostBase * (frostCoarse + frostLow * 0.699999988 * (frostFine * frostFine)) *
                                saturate(powExp2(actor::boundsAt(objectPos, 2) * 1.25, 10.0))) *
                       (1.0 - subsurface)) *
                      actor::surfaceState().y);
        color = frost.albedo(color);
        float3 highlight = actor::highlight(gDotV);
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::bloodiness());

        float rough = sampleMap(roughness, i.texcoord19().xy).x;
        float roughLayer = (sampleMap(tex115, uvLayer).x + sampleMap(tex115, uvNoise).x) * 0.5;
        float skinEm = glowMask * (1.0 - rim);
        float layerEm = ((sampleMap(tex99, uvNoise).x - skinEm) + sampleMap(tex99, uvLayer).x) * noise;

        // The wipe: the map with the floor's map under it, kept where they reach 0.99.
        float wipe = sampleMapWith(tex12, dissolveSampler, i.texcoord15().zw).x + clamp(sampleMap(tex94, i.texcoord12().xy).x, 0.0, 0.99);

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = lerp(rough, roughLayer, noise) * wet.smoothing(metalness);
        s.metal = frost.metal(metalness);
        s.ao = sampleMap(ao, i.texcoord17().xy).x * mat(AOMultiplier);
        s.viewNormal = viewNormal;
        s.emission = mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul), (hit.emission() + skinEm) + layerEm) /
                     readExposure(tex151, exposureSampler);
        s.visible = fadeKept(i);
        s.alpha = (wipe >= 0.99 ? 1.0 : 0.0) * albedoMap.w;
        return s;
    }
};
