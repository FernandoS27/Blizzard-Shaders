// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gsoft_parallaxocclusion`: the parallax-occluded world-dyed surface laid over
// the G-buffer. Its body is the VAT form's (EnvParallaxOcclusionVat: the height flippable
// by EnvInvert, the steps uncapped, no HSV shift) on the sub-normalized sets (VaSubLayout).
// `_emissive_flicker` shifts its maps by a bias the albedo's alpha keeps back, and glows
// through a map where the occlusion leaves it, flickering. `_wo_normals_distort2` marches from
// a UV a distortion map pushes, and glows by its emissive map there.

#include "prelude.slangh"
__include "graphs/env/scene/pom_vat";
__include "graphs/env/prop/va_sub";

namespace diablo4::soft
{
/// Where the parallax's ray meets the height map, and how much of the light reaches it.
struct ParallaxHit
{
    float2 shifted;
    float shadow;
};

/// EnvParallaxOcclusionVat's march from @p uv0 and its self-shadow.
ParallaxHit parallaxMarch(float2 uv0, Interpolants i)
{
    float2 dx = ddxCoarse(uv0), dy = ddyCoarse(uv0);
    float height = mat(EnvPomHeight);

    float3 geomNormal = i.viewNormal(), tanView = tangentView(-i.viewPosition(), i);
    float3 ray = float3(tanView.x, -tanView.y, tanView.z);
    float invLen = rsqrt(dot(ray, ray));
    float rayZ = ray.z * invLen;
    float2 offset = ray.xy * height * invLen * (sqrt(1.0 - rayZ * rayZ) / rayZ);

    int steps = env::pomStepsUncapped(abs(geomNormal.z));
    float stepHeight = 1.0 / float(steps);
    float2 step = stepHeight * offset;
    float2 uv = uv0;
    float layer = 1.0, previous = 1.0, sampled = 1.0;
    for (int k = 0; k < steps; k++)
    {
        uv -= step;
        sampled = env::pomHeightInverted(uv, dx, dy);
        layer -= stepHeight;
        if (sampled > layer)
            break;
        previous = sampled;
    }
    float above = layer + stepHeight;
    float after = layer - sampled, before = above - previous;
    float hit = (before * layer - after * above) / ((before + env::kPomEpsilon) - after);
    float2 shifted = uv0 - (1.0 - hit) * offset;

    // The self-shadow towards a light fixed at (1, 1, 1) in the world.
    float3 light = viewToTangent(mul((float3x3)scene::view(), float3(0.5, 0.5, 0.5)), i);
    float shadow;
    if (light.z < 0.0)
        shadow = 0.0;
    else
    {
        float3 toLight = float3(light.x, -light.y, light.z);
        float lightInvLen = rsqrt(dot(toLight, toLight));
        float lightZ = light.z * lightInvLen;
        int lightSteps = env::pomStepsUncapped(abs(lightZ));
        float lightStep = 1.0 / float(lightSteps);
        float2 march = toLight.xy * height * lightInvLen * (sqrt(1.0 - lightZ * lightZ) / lightZ) * lightStep;
        float penumbra = mat(EnvPomShadowPenumbra) * env::kPenumbraScale;
        float hitHeight = env::pomHeight(shifted, dx, dy);
        float level = (hitHeight + env::kPomEpsilon) + (hitHeight * -2.0 + 1.0) * mat(EnvInvert);
        float2 at2 = shifted;
        shadow = 1.0;
        for (int j = 0; j < lightSteps; j++)
        {
            at2 += march;
            float marchedHeight = env::pomHeightInverted(at2, dx, dy);
            level += lightStep;
            if (level < marchedHeight)
            {
                float depth = (1.0 - float(j) / float(lightSteps)) * (marchedHeight - level);
                shadow = min(shadow, penumbra * ((1.0 - depth) / depth));
            }
        }
    }
    ParallaxHit found;
    found.shifted = shifted;
    found.shadow = saturate((1.0 - mat(EnvPomShadowOpacity)) + shadow);
    return found;
}

/// The parallax-occluded surface on @p at's sets: EnvParallaxOcclusionVat's body.
Surface parallaxSurface(env::OwnUvs at, Interpolants i)
{
    ParallaxHit hit = parallaxMarch(at.maps.albedo, i);
    float2 shifted = hit.shifted;
    bool standard = mat(StandardTextureUVType) == UvSet.First;
    float3 base = sampleMap(albedo, shifted).rgb;

    Surface s;
    s.albedo = env::dyedAlbedo(base, at.maps.dyeMask, i) * hit.shadow;
    s.roughness = sampleMap(roughness, standard ? shifted : at.roughness).x;
    s.metal = sampleMap(metal, standard ? shifted : at.metal).x;
    s.ao = sampleMap(ao, at.maps.occlusion(standard ? shifted : at.ao)).x;
    s.normal = unpackNormal(sampleMap(normal, standard ? shifted : at.normal).xy);
    s.emission = 0.0;
    s.coverage = ditherVisible(i, ditherThreshold(i.position().xy));
    s.alpha = 1.0;
    return s;
}

/// The flickering parallax's glow map [inferred].
public property Texture2D<float4> parallaxGlowMap { get { return tex201; } }

/// The flickering parallax's sets: the scenes' own on TEXCOORD7-9, the glow map and the dye's
/// mask, the roughness; its flicker's phase on TEXCOORD12.x.
struct ParallaxFlickerUvs
{
    static env::OwnUvs sets(Interpolants i)
    {
        env::OwnUvs u = env::sceneOwnUvs(i.texcoord7(), i.texcoord8(), i.texcoord9());
        split(i.texcoord10(), u.maps.emissive, u.maps.dyeMask);
        u.roughness = i.texcoord11().xy;
        return u;
    }
    static float phase(Interpolants i) { return i.texcoord12().x; }
};

/// The distorted parallax's sets: the distortion map's and the maps' on TEXCOORD8, the
/// distortion's strength on TEXCOORD7.y [inferred: the instance's TEXCOORD16.y].
struct ParallaxDistortUvs
{
    float2 distortion, maps;
    float strength;

    __init(Interpolants i)
    {
        split(i.texcoord8(), distortion, maps);
        strength = i.texcoord7().y;
    }
};
} // namespace diablo4::soft

public struct EnvSoftParallaxOcclusion : IGraph
{
    public static Surface evaluate(Interpolants i) { return soft::parallaxSurface(VaSubLayout.uvs(i), i); }
};

/// `scene_def_gsoft_parallaxocclusion_emissive_flicker`: the maps read EnvVBias further down v
/// where the albedo's alpha (at the unshifted UV) is clear; the glow map, less the occlusion to
/// EnvEmissiveMaskPower, by Emissive, takes the albedo to EmissiveColor and the occlusion to 1,
/// and glows by the flicker and the time of day.
public struct EnvSoftParallaxEmissiveFlicker : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        env::OwnUvs at = soft::ParallaxFlickerUvs.sets(i);
        float bias = mat(EnvVBias) - mat(EnvVBias) * sampleMap(albedo, at.maps.albedo).a;
        soft::ParallaxHit hit = soft::parallaxMarch(at.maps.albedo, i);
        float2 shifted = float2(hit.shifted.x, bias + hit.shifted.y);
        bool standard = mat(StandardTextureUVType) == UvSet.First;

        float occlusion = sampleMap(ao, at.maps.occlusion(standard ? shifted : at.ao)).x;
        float mask = sampleMap(soft::parallaxGlowMap, at.maps.emissive).x * (1.0 - powExp2(occlusion, mat(EnvEmissiveMaskPower))) *
                     saturate(mat(Emissive));
        float3 color = env::dyedAlbedo(sampleMap(albedo, shifted).rgb, at.maps.dyeMask, i) * hit.shadow;

        Surface s;
        s.albedo = lerp(color, mat(EmissiveColor).xyz, mask);
        s.roughness = sampleMap(roughness, standard ? shifted : at.roughness).x;
        s.metal = sampleMap(metal, standard ? shifted : at.metal).x;
        s.ao = mask * (1.0 - occlusion) + occlusion;
        s.normal = unpackNormal(sampleMap(normal, standard ? shifted : at.normal).xy);
        s.emission = ((mat(Emissive) * env::flicker(soft::ParallaxFlickerUvs.phase(i))) * dayNightEmissive()) * mask;
        s.coverage = ditherVisible(i, ditherThreshold(i.position().xy));
        s.alpha = 1.0;
        return s;
    }
};

/// `scene_def_gsoft_parallaxocclusion_wo_normals_distort2`: the march starts from the maps' UV
/// (TEXCOORD8.zw) pushed by the distortion map (on 8.xy, its own sampler) by the U and V
/// strengths, the global one and TEXCOORD7.y [inferred: the instance's]; the normal map stays
/// unshifted, the albedo undyed, and the emissive map (sharpened) glows by the time of day.
public struct EnvSoftParallaxDistorted : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        soft::ParallaxDistortUvs uv = soft::ParallaxDistortUvs(i);
        float strength = uv.strength;
        float2 push = sampleMapWith(env::distortionMap, uvNoiseSampler, uv.distortion).xy * 2.0 - 1.0;
        float2 uv0 = float2(((push.x * strength) * mat(UVDistortion1UStrength)) * mat(UVDistortionGlobalStrength),
                            ((mat(UVDistortion1VStrength) * strength) * push.y) * mat(UVDistortionGlobalStrength)) +
                     uv.maps;
        soft::ParallaxHit hit = soft::parallaxMarch(uv0, i);
        float glowMask = env::sharpenedMask(sampleMap(emissiveMaskMap, uv0).x);

        Surface s;
        s.albedo = sampleMap(albedo, hit.shifted).rgb * hit.shadow;
        s.roughness = sampleMap(roughness, hit.shifted).x;
        s.metal = sampleMap(metal, hit.shifted).x;
        s.ao = sampleMap(ao, hit.shifted).x;
        s.normal = unpackNormal(sampleMap(normal, uv.maps).xy);
        s.emission = (dayNightEmissive() * mat(EnvEmissiveMultiplier)) * glowMask;
        s.coverage = ditherVisible(i, ditherThreshold(i.position().xy));
        s.alpha = 1.0;
        return s;
    }
};
