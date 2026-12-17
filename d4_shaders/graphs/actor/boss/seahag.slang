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

#include "prelude.slangh"

/// The tint's light (by its luma, steep) and its shade.
static const float kSeahagTintLight = 60.0;
static const float kSeahagTintShade = 0.05;
/// The death wipe's swipe at most, and where it is kept.
static const float kSeahagWipeMax = 0.99;

/// The angle around the bounds' axis and the height along it, with the axes turned so
/// that @p axis (CylinderAxis) is the cylinder's.
float2 seahagCylinder(float4 obj, float axis, bool invert)
{
    float3 objTurned = axis == CylinderAxis.Y ? obj.zxy
                     : axis == CylinderAxis.X ? obj.yzx
                     : obj.xyz;
    float3 boundsMax = axis == CylinderAxis.Y ? actor::boundsMax().zxy
                     : axis == CylinderAxis.X ? actor::boundsMax().yzx
                     : actor::boundsMax().xyz;
    float3 boundsMin = axis == CylinderAxis.Y ? actor::boundsMin().zxy
                     : axis == CylinderAxis.X ? actor::boundsMin().yzx
                     : actor::boundsMin().xyz;
    float3 unitPos = ((invert ? -objTurned : objTurned) - boundsMin) / (boundsMax - boundsMin);
    return float2(angleTurns(toSigned(unitPos.y), toSigned(unitPos.x)), 1.0 - unitPos.z);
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

struct BossSeahagDeathSkinUvs
{
    float vertexMask;
    float2 dissolveSwipe, metal, albedo, normal, skinTint, layer, deathWipe, noise, noiseSecond, ao;
    float2 subsurfaceMask, emissiveMask, noiseMask, roughness;
    [ForceInline] __init(Interpolants i)
    {
        vertexMask = i.texcoord11().z;
        split(i.texcoord12(), dissolveSwipe, metal);
        split(i.texcoord13(), albedo, normal);
        skinTint = i.texcoord14().xy;
        split(i.texcoord15(), layer, deathWipe);
        split(i.texcoord16(), noise, noiseSecond);
        split(i.texcoord17(), ao, subsurfaceMask);
        split(i.texcoord18(), emissiveMask, noiseMask);
        roughness = i.texcoord19().xy;
    }
};

public struct BossSeahagDeathSkin : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        BossSeahagDeathSkinUvs uv = BossSeahagDeathSkinUvs(i);
        actor::Pixel px = actor::Pixel(i);
        float2 uvLayer = uv.layer;
        float vertexMask = uv.vertexMask;

        // The noise layer's UVs: a UV set or the bounds' cylinder, pushed by the distortion.
        float type = mat(ChrNoiseUVType);
        float2 uvDistort = type == LayerUv.First ? px.uv0.xy : type == LayerUv.Second ? px.uv0.zw :
                           type == LayerUv.BoundsCylinder ? actor::boundsCylinderUv(px.objectPos) : px.uv0.xy;
        float2 distortXy = toSigned(sampleMapWith(actor::distortionMap, dissolveNoiseSampler,
                                        matTexTransform(D4_MATTEX_SEAHAG_DISTORTION, uvDistort)).xy);
        float2 cylinder = seahagCylinder(px.objectPos, mat(CylindricalUVProjectionDirection),
                                         matOn(InvertCylindricalUVs));
        float2 uvOffset = float2(mat(UVDistortion1UStrength) * distortXy.x, mat(UVDistortion1VStrength) * distortXy.y) *
                          mat(UVDistortionGlobalStrength);
        float2 uvNoise = type == LayerUv.First ? uv.noise
                       : type == LayerUv.Second ? uv.noiseSecond
                       : type == LayerUv.BoundsCylinder ? cylinder
                       : float2(0.0, 0.0);
        float noise =
            ((sampleMapWith(actor::dissolveNoiseMap, dissolveNoiseSampler, uvNoise + uvOffset).x *
              mat(NoiseMultiplyContrastFactor)) *
                       sampleMapWith(actor::dissolveNoiseMap, dissolveNoiseSampler, uvOffset + uvLayer).x) *
                      sampleMap(actor::noiseMaskMap, uv.noiseMask).x;

        // Normal: the layer's two normals blended, over the skin's map where the noise is.
        float2 layerXy = toSigned(sampleMap(actor::layerNormalMap, uvLayer).xy);
        float layerZ = normalZ(layerXy);
        float2 noiseXy = toSigned(sampleMap(actor::layerNormalMap, uvNoise).xy);
        float noiseZ = normalZ(noiseXy);
        float3 layerN =
            normalize(float3(noiseXy.x * layerZ + noiseZ * layerXy.x, noiseXy.y * layerZ + noiseZ * layerXy.y,
                                         noiseZ * layerZ));
        float2 skinXy = toSigned(sampleMap(normal, uv.normal).xy);
        float skinZ = normalZ(skinXy);
        float3 skinN = float3(skinXy, skinZ);
        float3 n = lerp(skinN,
                        normalize(float3(skinXy.x * layerN.z + layerN.x * skinZ, skinXy.y * layerN.z + layerN.y * skinZ,
                                                skinZ * layerN.z)), noise);

        float3 viewNormal = mul(n, px.tbn);

        // The rim: the fresnel off the skin's own normal, inverted where the material says.
        float rim = actor::fresnel(dot(px.viewVec, normalize(mul(skinN, px.tbn))), mat(FresnelDoubleSided),
                                   mat(FresnelPower), mat(FresnelSlope));
        rim = invertBy(rim, asSwitch(mat(FresnelInverse)));

        // Albedo: the skin away from the rim and its dark parts fades to its translucency
        // map's tint, glows toward the colour on the emissive mask, then the layer's noisy
        // colour where the noise is.
        float3 tint = sampleMap(actor::skinTintMap, uv.skinTint).xyz;
        float lit = saturate(saturate(1.0 - lumaRec709(tint) * kSeahagTintLight) + rim);
        float4 albedoMap = sampleMap(albedo, uv.albedo);
        float glowMask = mat(EmissiveMultiplier) * sampleMap(emissiveMaskMap, uv.emissiveMask).x;
        float3 color = lerp(tint * kSeahagTintShade, albedoMap.xyz, lit);
        color = lerp(color, mat(ColorGlowColor).xyz, saturate(glowMask));
        float3 noiseColor = sampleMap(actor::noiseColorMap, uvLayer).xyz * mat(ColorNoiseMultiplier) *
                            sampleMap(actor::noiseColor2Map, uvNoise).xyz;
        color = lerp(color, noiseColor, noise);

        actor::HitFlash hit = px.hit(viewNormal);
        color = hit.over(color);

        float metalness = lerp(sampleMap(metal, uv.metal).x, mat(Metalness), noise);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Monster);
        color = color * wet.darkening(metalness);

        // Frost: an ice tint where the frozen state and the vertex mask allow, off the subsurface.
        float subsurface = sampleMap(subsurfaceMaskMap, uv.subsurfaceMask).x;
        float frostLow = saturate((vertexMask - kFrostLowStart) * 2.0);
        float frostHigh = powExp2(saturate((saturate(vertexMask) - kFrostHighStart) * 2.0), kFrostHighPower);
        float frostFine = frostLow * sampleMap(actor::frostNoiseMap, px.objectPos.xy * kFrostFineTiling).x;
        float frostCoarse = sampleMap(actor::frostNoiseMap, px.objectPos.xy * kFrostCoarseTiling).x *
                            saturate(frostHigh);
        float frostBase = sampleMap(actor::frostNoiseMap, mad(px.uv0.xy, 2.0, actor::frostScroll())).x;
        actor::Frost frost =
            actor::Frost((saturate(frostBase * (frostCoarse + frostLow * kFrostFineWeight * (frostFine * frostFine)) *
                                   saturate(powExp2(actor::boundsAt(px.objectPos, 2) * kFrostHeightScale,
                                                    kFrostHeightPower))) *
                          (1.0 - subsurface)) * actor::surfaceState().y);
        color = frost.albedo(color);
        float3 highlight = actor::highlight(px.gDotV);
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::bloodiness());

        float rough = sampleMap(roughness, uv.roughness).x;
        float roughLayer = (sampleMap(actor::layerRoughnessMap, uvLayer).x +
                            sampleMap(actor::layerRoughnessMap, uvNoise).x) * 0.5;
        float skinEm = glowMask * (1.0 - rim);
        float layerEm = ((sampleMap(actor::layerEmissiveMap, uvNoise).x - skinEm) +
                         sampleMap(actor::layerEmissiveMap, uvLayer).x) * noise;

        // The wipe: the map with the floor's map under it, kept where they reach 0.99.
        float wipe = sampleMapWith(actor::deathWipeMap, dissolveSampler, uv.deathWipe).x +
                     clamp(sampleMap(actor::dissolveSwipeMap, uv.dissolveSwipe).x, 0.0, kSeahagWipeMax);

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = lerp(rough, roughLayer, noise) * wet.smoothing(metalness);
        s.metal = frost.metal(metalness);
        s.ao = sampleMap(ao, uv.ao).x * mat(AOMultiplier);
        s.viewNormal = viewNormal;
        s.emission = actor::emitted(highlight, (hit.emission() + skinEm) + layerEm);
        s.visible = fadeKept(i);
        s.alpha = (wipe >= kSeahagWipeMax ? 1.0 : 0.0) * albedoMap.w;
        return s;
    }
};
