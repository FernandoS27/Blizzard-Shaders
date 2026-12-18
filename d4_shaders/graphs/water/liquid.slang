// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_water_liquid_dissolve_skinned` (V5 round 4, layer 18): a liquid on a skinned prop,
// shallow to deep with the scene's depth behind it, foam over it where its map says, two
// normal maps pushed by the actor's UV distortion, and the Hatred props' dissolve cutting it.

#include "prelude.slangh"
__include "graphs/env/hatred/hatred";

/// Where the liquid reads its maps (vertex program 243's sets).
public struct WaterLiquidUvs
{
    public float2 distortion, foam, emissiveMask, color, normal1, normal2, dissolveFirst, dissolveSecond;

    public __init(Interpolants i)
    {
        distortion = i.texcoord14().xy;
        foam = i.texcoord13().xy;
        emissiveMask = i.texcoord13().zw;
        color = i.texcoord11().xy;
        normal1 = i.texcoord10().xy;
        normal2 = i.texcoord9().zw;
        dissolveFirst = i.texcoord15().xy;
        dissolveSecond = i.texcoord9().xy;
    }

    public float2 dissolve() { return mat(ZSwitchUVsetsUVDissolve) == UvSet.Second ? dissolveSecond : dissolveFirst; }
};

namespace diablo4::water
{
/// The liquid's two normal maps [inferred: tex48 on the first normal set, tex47 on the
/// second] and its foam [inferred: tex19].
public property Texture2D<float4> liquidNormalMap1 { get { return tex48; } }
public property Texture2D<float4> liquidNormalMap2 { get { return tex47; } }
public property Texture2D<float4> liquidFoamMap { get { return tex19; } }

/// The CBMatTex transforms the world-space sets take: the second normal's, the first's, the
/// colour's and the foam's.
static const int kLiquidNormal2Transform = 1;
static const int kLiquidNormal1Transform = 2;
static const int kLiquidColorTransform = 4;
static const int kLiquidFoamTransform = 6;

/// The UV distortion's push at @p strength: the distortion map's signed @p distort by
/// UVDistortion1's U and V strengths, the global strength and the actor's clock.
float2 liquidPush(float2 distort, float strength)
{
    float global = mat(UVDistortionGlobalStrength);
    return float2(((mat(UVDistortion1UStrength) * distort.x) * global) * actor::uvClock() * strength,
                  ((mat(UVDistortion1VStrength) * distort.y) * global) * actor::uvClock() * strength);
}

/// 1 where the props' dissolve keeps the pixel, as the Hatred dissolves run it: the map at
/// @p uv weighted by the direction (the bounds' axis or down the map's V), below its run
/// (DissolveContribution, or the appearance's age at Speed), else 0.
float liquidDissolveKept(float2 uv, Interpolants i)
{
    float3 dir = float3(mat(EnvDirX), mat(EnvDirY), mat(EnvDirZ));
    float along = saturate(abs(dot(boundsUvw(ObjectLayout.objectPos(i).xyz), dir)));
    bool flip = matOn(EnvFlipDirection);
    float directional = 1.0;
    if (mat(DissolveDirectionalMethods) == DissolveDirection.Axis)
        directional = flip ? 1.0 - along : along;
    else if (mat(DissolveDirectionalMethods) == DissolveDirection.UvDown)
        directional = flip ? uv.y : 1.0 - uv.y;
    float value = directional *
                  lerp(1.0, sampleMap(env::hatredDissolveMap, uv).x, mat(AlphaTextureDissolveContribution));
    float run = mat(DissolveAnimationMethod) == DissolveDriver.Value ? mat(DissolveContribution)
                                                                     : saturate(appearance::age() * mat(Speed));
    float progress = matOn(EnvUseFadeIn) ? run : 1.0 - run;
    return value < progress ? 1.0 : 0.0;
}

/// The two normal maps at @p uv1 and @p uv2, the second over the first, unnormalised.
float3 liquidNormals(float2 uv1, float2 uv2)
{
    float3 n1 = unpackNormal(sampleMap(liquidNormalMap1, uv1).xy);
    float3 n2 = unpackNormal(sampleMap(liquidNormalMap2, uv2).xy);
    return float3(n2.xy * n1.z + n1.xy * n2.z, n2.z * n1.z);
}

/// liquidNormals normalised and scaled by EnvWaterNormalIntensity about +z (in the program's
/// float order), in tangent space.
float3 liquidNormal(float2 uv1, float2 uv2)
{
    float3 blended = liquidNormals(uv1, uv2);
    float inv = rsqrt(dot(blended, blended));
    float k = mat(EnvWaterNormalIntensity);
    return float3((k * blended.x) * inv, (k * blended.y) * inv, (inv * blended.z - 1.0) * k + 1.0);
}
} // namespace diablo4::water

/// `prop_water_liquid_dissolve_skinned`: blended by its soft edge (BlendSoftEdge).
public struct WaterLiquidDissolve : IViewGraph
{
    public static Surface evaluate(Interpolants i)
    {
        WaterLiquidUvs uv = WaterLiquidUvs(i);
        float3 world = worldPosition(i);
        float2 worldUv = float2(mat(WorldSpaceTextureScale) * world.x, mat(WorldSpaceTextureScale) * world.y);
        float2 distort = toSigned(sampleMapWith(env::distortionMap, uvNoiseSampler, uv.distortion).xy);

        // The sets on the mesh or in the world, each pushed by its share of the distortion.
        float2 foamUv = (matOn(Alpha1WorldSpaceUV) ? uvTransform(water::kLiquidFoamTransform, worldUv) : uv.foam) +
                        water::liquidPush(distort, mat(UVDistortionShapeStrength));
        float2 colorUv = (matOn(ColorWorldSpaceUV) ? uvTransform(water::kLiquidColorTransform, worldUv) : uv.color) +
                         water::liquidPush(distort, mat(UVDistortionColorStrength));
        float2 normalPush = water::liquidPush(distort, mat(UVDistortionNormalStrength));
        bool worldNormals = matOn(Normal1WorldSpaceUV);
        float2 normal1Uv = (worldNormals ? uvTransform(water::kLiquidNormal1Transform, worldUv) : uv.normal1) +
                           normalPush;
        float2 normal2Uv = (worldNormals ? uvTransform(water::kLiquidNormal2Transform, worldUv) : uv.normal2) +
                           normalPush;

        // Shallow to deep with the scene's depth behind, the foam's colour over it.
        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        float deep = powExp2(forward::softFade(gap, mat(EnvSoftAlphaDistanceWaterAlbedo)),
                             mat(WaterAlbedoDistancePower));
        float3 liquid = lerp(mat(WaterAlbedoShallowColorOverride).xyz, mat(WaterAlbedoDeepColorOverride).xyz, deep);
        float3 foamColor = sampleMap(albedo, colorUv).rgb * mat(EnvWaterFoamColorMul).xyz;
        float foam = saturate(sampleMap(water::liquidFoamMap, foamUv).x * mat(EnvWaterFoamFlowIntensity));

        float threshold = ditherThreshold(i.position().xy);
        float glow = sampleMap(emissiveMaskMap, uv.emissiveMask).x * mat(EmissiveMultiplier);
        glow = matOn(ExposureCompensationEnabled) ? unexposed(glow) : glow;

        Surface s;
        s.albedo = env::softPlainAlbedo(lerp(liquid, foamColor, foam));
        s.roughness = roughnessLerp(mat(Roughness), mat(EnvRoughnessLerp));
        s.metal = gbuffer::encodeMetalOver(boostedMetal(mat(Metalness)), mat(SpecularReflectance));
        s.ao = 1.0;
        s.normal = tangentToView(water::liquidNormal(normal1Uv, normal2Uv), i);
        s.emission = ditheredGlow(glow * mat(RemotePlayerAlphaFadeValue), threshold);
        s.coverage = ditherVisible(i, threshold) *
                     saturate((i.fade() * env::kHatredAlphaGain) * water::liquidDissolveKept(uv.dissolve(), i));
        s.alpha = 1.0;
        return s;
    }
};
