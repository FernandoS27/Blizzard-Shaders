// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The parallax portals (V5 round 3, fork U): `vfx_actor_unique_townPortal` and
// `vfx_actor_unique_treasureGoblin_portal` (and `_noZBuffer`). The colour map is read through a
// parallax occlusion of its own alpha (the height, flippable), tinted by the noises; the alpha
// is the shape's; the glow the noises by the emissive mask. The UV pairs are packed from
// TEXCOORD8 (D4_VFX_PAIR_<role>); noise 1's UV rides TEXCOORD7. Root: roots/vfx/particle_ps.slang.

#include "prelude.slangh"

/// The portal's own interpolant: noise 1's UV.
struct VfxParallaxPortalLayout
{
    [ForceInline] static float2 noise1Uv(Interpolants i) { return i.texcoord7().xy; }
};

namespace diablo4::parallaxPortal
{
/// The parallax's steps: at most 32; its hit's divisor kept off 0.
static const float kMostSteps = 32.0;
static const float kHitEpsilon = 0.001;
/// Noise 2's swirl: the map raised to 1.5. The colour's tint by it: noise 1 by 0.2, less 0.1.
static const float kSwirlPower = 1.5;
static const float kTintScale = 0.2;
static const float kTintOffset = -0.1;

/// The parallax's steps at the view's facing @p cosine: Env Pom Max Samples facing it, Min
/// Samples edge-on, 1..32.
int steps(float cosine)
{
    float most = clamp(mat(EnvPomMaxSamples), 1.0, kMostSteps);
    float least = clamp(mat(EnvPomMinSamples), 1.0, kMostSteps);
    return min(max(int(floor(cosine * (least - most) + most)), 1), int(kMostSteps));
}

/// The colour pair @p start moved by the parallax occlusion of the colour map's alpha: marched
/// in steps along @p offset (the full depth's shift) until the height rises over the layer.
float2 occluded(float2 start, float2 offset, int count)
{
    float2 dx = ddxCoarse(start), dy = ddyCoarse(start);
    float flip = invertBy(mat(EnvInvertHeights), mat(EnvInvertParallax));
    float stepHeight = 1.0 / float(count);
    float2 step = stepHeight * offset;
    float2 uv = start;
    float layer = 1.0, previous = 1.0, sampled = 1.0;
    for (int k = 0; k < count; k++)
    {
        uv -= step;
        sampled = invertBy(vfx::colorMap.SampleGrad(pomSampler, uv, dx, dy).w, flip);
        layer -= stepHeight;
        if (sampled > layer)
            break;
        previous = sampled;
    }
    float above = layer + stepHeight;
    float after = layer - sampled, before = above - previous;
    float hit = (before * layer - after * above) / ((before + kHitEpsilon) - after);
    return start - (1.0 - hit) * offset;
}
} // namespace diablo4::parallaxPortal

/// A parallax portal.
public struct VfxActorParallaxPortal : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float swirl = powExp2(sampleMap(vfx::noiseMap2, vfxPair(i, D4_VFX_PAIR_noise2)).x, parallaxPortal::kSwirlPower);
        float noise1 = sampleMap(vfx::noiseMap1, VfxParallaxPortalLayout.noise1Uv(i)).x;

        float3 tanView = tangentView(-i.viewPosition(), i);
        float3 ray = float3(tanView.x, -tanView.y, tanView.z);
        float invLen = rsqrt(dot(ray, ray));
        float rayZ = invLen * ray.z;
        float slope = (sqrt(1.0 - rayZ * rayZ) * (1.0 - mat(EnvInvertParallax) * 2.0)) / rayZ;
        float2 offset = float2(((ray.x * mat(EnvPomHeight)) * invLen) * slope, ((mat(EnvPomHeight) * ray.y) * invLen) * slope);
        int count = parallaxPortal::steps(abs(i.viewNormal().z));
        float2 shifted = parallaxPortal::occluded(vfxPair(i, D4_VFX_PAIR_color), offset, count);

        float3 color = sampleMapWith(vfx::colorMap, vfxNoiseSampler, shifted).xyz +
                       (noise1 * parallaxPortal::kTintScale + parallaxPortal::kTintOffset) * swirl;
        color = matOn(UseVertexColor) ? color * i.color0().xyz : color;
        float3 recolored = vfxRecolor<VfxActorSkinned>(color * mat(ColorGlobalTint).xyz);

        float shape = sampleMapWith(vfx::shapeMap, vfxNoiseSampler, vfxPair(i, D4_VFX_PAIR_shape)).x;
        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        float exposure = viewExposure();
        float alpha = vfxBlendAlpha(i, shape, gap, exposure);
        float glow = (swirl * noise1) * sampleMapWith(emissiveMaskMap, emissiveMaskSampler, vfxPair(i, D4_VFX_PAIR_mask)).x;
        return float4(VfxBlendFogPlain.apply(i, vfx::edgeLitColor(recolored, shape, glow, exposure, gap)), alpha);
    }
};
