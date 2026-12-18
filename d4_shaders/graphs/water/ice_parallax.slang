// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gsoft_parallax_ice`: ice laid over the terrain (layer 18). Away from the scene behind
// it, the terrain's virtual texture shows; near it, the world-dyed albedo, toward a colour read a
// depth under the surface along the eye's ray reflected off the normal map (graphs/water/ice.slang's
// depth colour), brightened by the depth map. The soft edge, dithered, cuts it.
// `scene_def_gsoft_parallax_ice_soulstone`: the same ice under two normal maps and a detail map,
// lit by a mapped glint, its water the scene behind seen through a mapped depth.
// `scene_def_gsoft_parallax`: the depth colour alone, laid by the soft edge.

#include "prelude.slangh"
__include "graphs/env/scene/variants";
__include "graphs/env/scene/vtex";
__include "graphs/water/ice";

namespace diablo4::water
{
/// How fast the depth colour's reach grows with the gap behind the ice: its power, at twice the gap.
static const float kParallaxNearPower = 0.6;
/// The soft edge's sharpness: 0 at the scene behind, kept from a fifth of a unit on.
static const float kParallaxSoftSharpness = 5.0;
/// The depth map brightens the depth colour from 3 to 5 times.
static const float kDepthGainBase = 3.0;

/// The eye's ray to this pixel (from the effects' eye) in the template's tangent space.
float3 eyeRayTangent(Interpolants i)
{
    float4x4 toWorld = scene::inverseView();
    float3 camera = float3(toWorld[0].w, toWorld[1].w, toWorld[2].w);
    return viewToTangent(mul((float3x3)scene::view(), (camera - scene::vfxEyePosition()) + viewToWorld(i.viewPosition())), i);
}

/// The UV the depth colour is read at: @p uv moved along the eye's ray reflected off the tangent
/// normal @p n (its xy by EnvDepthDistortion, all of it by @p near), EnvDepthDistance times
/// @p near deep, in texels of the depth map.
float2 parallaxDepthUv(float2 uv, float3 n, float near, Interpolants i)
{
    float3 axis = float3((mat(EnvDepthDistortion) * n.x) * near, (mat(EnvDepthDistortion) * n.y) * near,
                         near * (n.z - 1.0) + 1.0);
    float3 mirrored = reflect(eyeRayTangent(i), axis);
    uint width, height, levels;
    iceDepthMap.GetDimensions(0, width, height, levels);
    float reach = (mat(EnvDepthDistance) * near) / abs(mirrored.z);
    return float2(((1.0 / width) * mirrored.x) * reach + uv.x, uv.y - ((1.0 / height) * mirrored.y) * reach);
}

/// The terrain's virtual texture under the ice: its colour, its normal in tangent space, its
/// roughness and its flag bits.
struct IceTerrain
{
    float3 color, normal;
    float roughness, bits;

    __init(Interpolants i)
    {
        env::VirtualMips m = env::virtualMips(i);
        color = lerp(env::cacheAlbedo(m.fine.albedo()), env::cacheAlbedo(m.coarse.albedo()), m.blend);
        normal = viewToTangent(mul((float3x3)scene::view(), env::cacheNormal(lerp(m.fine.normal(), m.coarse.normal(), m.blend))), i);
        roughness = lerp(m.fine.roughMetal().x, m.coarse.roughMetal().x, m.blend);
        bits = lerp(m.fine.flagsAo().x, m.coarse.flagsAo().x, m.blend);
    }
};

/// The soulstone ice's maps [inferred]: the second normal map; the reach of the depth colour; the
/// first detail map's strength; the glint, read along the view reflected off the second detail
/// map; what keeps the roughness from EnvRoughnessLerp; and the transmission, which places the
/// water's depth, its absorption and the glow between their materials' bounds.
public property Texture2D<float4> soulstoneNormalMap { get { return tex47; } }
public property Texture2D<float4> parallaxReachMap { get { return tex99; } }
public property Texture2D<float4> detailStrengthMap { get { return tex98; } }
public property Texture2D<float4> fakeSpecularMap { get { return tex90; } }
public property Texture2D<float4> roughnessMaskMap { get { return tex97; } }
public property Texture2D<float4> transmissionMap { get { return tex104; } }

/// The soulstone's depth map brightens its depth colour from 1 to 5 times.
static const float kSoulstoneDepthGain = 4.0;
/// The glint's share added over the albedo beside the reflection colour's.
static const float kGlintShare = 0.2;

/// The tangent normal @p n scaled by @p k about +z.
float3 aboutZ(float3 n, float k) { return float3(n.x * k, n.y * k, (n.z - 1.0) * k + 1.0); }

/// @p over laid on @p base, @p base's xy kept and its z replaced by EnvNormalBlendOverwriteStrength.
float3 overwritten(float3 base, float3 over)
{
    float strength = mat(EnvNormalBlendOverwriteStrength);
    return float3((base.xy + over.xy) - strength * base.xy, strength * (over.z - base.z) + base.z);
}

/// parallaxDepthUv's shift, the reach scaled by the map's @p height first: subtract its y.
float2 parallaxShift(float3 n, float near, float height, Interpolants i)
{
    float3 axis = float3((mat(EnvDepthDistortion) * n.x) * near, (mat(EnvDepthDistortion) * n.y) * near,
                         near * (n.z - 1.0) + 1.0);
    float3 mirrored = reflect(eyeRayTangent(i), axis);
    uint width, depthHeight, levels;
    iceDepthMap.GetDimensions(0, width, depthHeight, levels);
    float reach = ((height * near) * mat(EnvDepthDistance)) / abs(mirrored.z);
    return float2(((1.0 / width) * mirrored.x) * reach, ((1.0 / depthHeight) * mirrored.y) * reach);
}

/// @p uv moved by parallaxShift's @p shift.
float2 shifted(float2 uv, float2 shift) { return float2(shift.x + uv.x, uv.y - shift.y); }
} // namespace diablo4::water

/// The parallax ice's sets: the maps and the dye's mask (TEXCOORD7), the depth's (TEXCOORD8).
struct WaterIceParallaxUvs
{
    float2 maps, dyeMask, depth;

    __init(Interpolants i)
    {
        split(i.texcoord7(), maps, dyeMask);
        depth = i.texcoord8().xy;
    }
};

/// The ice's normal, roughness and flag bits (water::kIceSurfaceBits) toward the terrain's away
/// from the scene behind it (graphs/water/ice.slang's nearness); its albedo the depth colour over
/// the dyed albedo by EnvDepthBlendBias, brightened by the depth map; no occlusion.
public struct WaterIceParallax : IViewGraph
{
    public static Surface evaluate(Interpolants i)
    {
        WaterIceParallaxUvs uv = WaterIceParallaxUvs(i);
        float3 n = unpackNormal(sampleMap(normal, uv.maps).xy);
        float near = powExp2(saturate(forward::depthGap(i.viewPosition().z, i.position().xy) * 2.0), water::kParallaxNearPower);
        float2 colorUv = water::parallaxDepthUv(uv.depth, n, near, i);

        float3 color = env::dyedAlbedo(sampleMap(albedo, uv.maps).rgb, uv.dyeMask, i);
        float3 deep = lerp(color, sampleMap(water::iceDepthColorMap, colorUv).rgb, mat(EnvDepthBlendBias)) *
                      (sampleMap(water::iceDepthMap, uv.depth).x * 2.0 + water::kDepthGainBase);
        float nearness = powExp2(saturate(forward::depthGap(i.viewPosition().z, i.position().xy) * 2.0), water::kIceNearPower);
        water::IceTerrain terrain = water::IceTerrain(i);
        float kept = water::softEdge(i, water::kParallaxSoftSharpness) < ditherNoise(i.position().xy) ? 0.0 : 1.0;

        Surface s;
        s.albedo = lerp(terrain.color, deep, nearness);
        s.roughness = lerp(terrain.roughness, sampleMap(roughness, uv.maps).x, nearness);
        s.metal = gbuffer::encodeMetalOver(sampleMap(metal, uv.maps).x, lerp(terrain.bits, water::kIceSurfaceBits, nearness));
        s.ao = 1.0;
        s.normal = tangentToView(lerp(terrain.normal, n, nearness), i);
        s.emission = 0.0;
        s.coverage = kept;
        s.alpha = 1.0;
        return s;
    }
};

/// The soft parallax's sets: the maps' and the depth's (TEXCOORD7), the dye's mask (8.xy).
struct SoftParallaxUvs
{
    float2 maps, depth, dyeMask;

    __init(Interpolants i)
    {
        split(i.texcoord7(), maps, depth);
        dyeMask = i.texcoord8().xy;
    }
};

/// `scene_def_gsoft_parallax` (layer 22): the dyed albedo toward the depth colour by
/// EnvDepthBlendBias, read as far down as the depth map says. No terrain, no occlusion; its
/// normal in the tangent frame.
public struct EnvSoftParallaxDepthColor : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        SoftParallaxUvs uv = SoftParallaxUvs(i);
        float3 n = unpackNormal(sampleMap(normal, uv.maps).xy);
        float2 colorUv = water::parallaxDepthUv(uv.depth, n, sampleMap(water::iceDepthMap, uv.depth).x, i);
        float3 color = env::dyedAlbedo(sampleMap(albedo, uv.maps).rgb, uv.dyeMask, i);

        Surface s;
        s.albedo = lerp(color, sampleMap(water::iceDepthColorMap, colorUv).rgb, mat(EnvDepthBlendBias));
        s.roughness = sampleMap(roughness, uv.maps).x;
        s.metal = sampleMap(metal, uv.maps).x;
        s.ao = 1.0;
        s.normal = n;
        s.emission = 0.0;
        s.coverage = 1.0;
        s.alpha = 1.0;
        return s;
    }
};

/// The soulstone ice's sets: the second normal map's and the maps' (TEXCOORD7), the roughness
/// mask's and the occlusion's (8), the detail strength's and the reach's (9), the two detail
/// maps' (10), the transmission's and the depth's (11), the dye's mask (12.xy).
struct WaterSoulstoneUvs
{
    float2 second, maps, roughnessMask, occlusion, detailStrength, reach, detail1, detail2, transmission, depth, dyeMask;

    __init(Interpolants i)
    {
        split(i.texcoord7(), second, maps);
        split(i.texcoord8(), roughnessMask, occlusion);
        split(i.texcoord9(), detailStrength, reach);
        split(i.texcoord10(), detail1, detail2);
        split(i.texcoord11(), transmission, depth);
        dyeMask = i.texcoord12().xy;
    }
};

/// WaterIceParallax's ice, its normal the normal map, the second one and the first detail map laid
/// over by EnvNormalBlendOverwriteStrength; the depth colour reaches as far as a map says. Its
/// albedo adds a glint and the scene behind (bent by the normal scaled by EnvWaterNormalIntensity)
/// seen through the transmission's depth, both toward EnvFresnelColor by the fresnel; the
/// transmission also lights it.
public struct WaterIceSoulstone : IViewGraph
{
    public static Surface evaluate(Interpolants i)
    {
        WaterSoulstoneUvs uv = WaterSoulstoneUvs(i);
        float3 n = unpackNormal(sampleMap(normal, uv.maps).xy);
        float near = powExp2(saturate(forward::depthGap(i.viewPosition().z, i.position().xy) * 2.0), water::kParallaxNearPower);
        float2 shift = water::parallaxShift(n, near, sampleMap(water::parallaxReachMap, uv.reach).x, i);

        // The normal: the second map, then the first detail map, each laid over the last.
        float3 second = unpackNormal(sampleMap(water::soulstoneNormalMap, uv.second).xy);
        float3 laid = normalize(water::overwritten(water::aboutZ(n, mat(NormalIntensity)), water::aboutZ(second, mat(Normal1Intensity))));
        float strength = sampleMap(water::detailStrengthMap, uv.detailStrength).x *
                             (mat(MaxNormalIntensityDetailMap1) - mat(MinNormalIntensityDetailMap1)) +
                         mat(MinNormalIntensityDetailMap1);
        float3 detail = water::aboutZ(unpackNormal(sampleMap(detailNormalMap1, uv.detail1).xy), strength);
        laid = normalize(water::overwritten(laid, detail));
        float nearness = powExp2(saturate(forward::depthGap(i.viewPosition().z, i.position().xy) * 2.0), water::kIceNearPower);
        water::IceTerrain terrain = water::IceTerrain(i);
        float3 surfaceNormal = lerp(terrain.normal, laid, nearness);

        // The glint, along the view reflected off the second detail map in world space.
        float3 glintNormal = viewToWorld(tangentToView(unpackNormal(sampleMap(detailNormalMap2, water::shifted(uv.detail2, shift)).xy), i));
        float2 glintUv = reflect(normalize(-i.viewPosition()), glintNormal).xy;
        float3 glint = sampleMap(water::fakeSpecularMap, glintUv).rgb * mat(IGCFakeSpecStrength) * mat(IGCReflectionColor).xyz;

        float3 color = env::dyedAlbedo(sampleMap(albedo, uv.maps).rgb, uv.dyeMask, i);
        float3 deep = lerp(color, sampleMap(water::iceDepthColorMap, water::shifted(uv.depth, shift)).rgb, mat(EnvDepthBlendBias)) *
                      (sampleMap(water::iceDepthMap, uv.depth).x * water::kSoulstoneDepthGain + 1.0);
        float fresnel = env::gemFresnel(i).env;
        float boost = mat(EnvFresnelColorBoost) * fresnel;
        float3 bent = tangentToView(normalize(water::aboutZ(surfaceNormal, mat(EnvWaterNormalIntensity))), i);
        float3 seen = water::refracted(water::refractedUv(water::screenUv(i), bent, i.viewPosition().z)) *
                      mat(WaterAlbedoDeepColorOverride).xyz;
        float3 lit = lerp(lerp(terrain.color, deep, nearness), mat(EnvFresnelColor).xyz, boost) + mat(IGCReflectionColor).xyz * glint;

        // The transmission: the water's depth, its absorption and the glow.
        float transmission = sampleMap(water::transmissionMap, water::shifted(uv.transmission, shift)).x;
        float waterDepth = transmission * (mat(WaterAlbedoDepthMin) - mat(WaterAlbedoDepthMax)) + mat(WaterAlbedoDepthMax);
        float3 through = water::absorbed(waterDepth * kNegLog2E, mat(ColorTint).xyz) * lerp(seen, mat(EnvFresnelColor).xyz, boost);
        float absorption = transmission * (mat(MaxTransAbsorption) - mat(MinTransAbsorption)) + mat(MinTransAbsorption);
        float kept = towardOne(sampleMap(water::roughnessMaskMap, uv.roughnessMask).x, mat(EnvRoughnessLerp));

        Surface s;
        s.albedo = (lit + glint * water::kGlintShare) + (through - lit) * absorption;
        s.roughness = towardOne(lerp(terrain.roughness, sampleMap(roughness, uv.maps).x, nearness), kept);
        s.metal = gbuffer::encodeMetalOver(sampleMap(metal, uv.maps).x, lerp(terrain.bits, water::kIceSurfaceBits, nearness));
        s.ao = sampleMap(ao, uv.occlusion).x;
        s.normal = tangentToView(surfaceNormal, i);
        s.emission = (transmission * (mat(EmissiveTransMax) - mat(EmissiveTransMin)) + mat(EmissiveTransMin)) +
                     mat(MaskFresnelSlopeEmissive) * fresnel;
        s.coverage = 1.0;
        s.alpha = 1.0;
        return s;
    }
};
