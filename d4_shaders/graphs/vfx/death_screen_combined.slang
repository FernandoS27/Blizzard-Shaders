// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `vfx_actor_unique_deathScreen_combined` (V5 round 3, fork L4): fork H's death screen
// (graphs/vfx/death_screen.slang) with its graph's own values baked in. Its layers turn about
// the centre of uv0 at fixed speeds and tilings, moved by H's two distortions; noise 2 (`14`) by
// noise 1 (`12`) under the dissolve, and a wisp noise (`42`, read as the polar particles read)
// under noise 2's glow, each with the ripple mask added. The wisps' gradient goes toward a
// fixed blue where a cut (`16`) thins it, then toward the edge gradient (`90`) where the edge
// keeps the noise; the glow is the gradient at noise 1's product. No recolour, hostile tint,
// fog or depth. The UV pairs are packed from TEXCOORD9 (D4_VFX_PAIR_<role>). Root:
// roots/vfx/particle_ps.slang.

#include "prelude.slangh"

__include "graphs/vfx/death_screen";
__include "graphs/vfx/particle_gbuffer";

// The cut's, the edge's and the ripple's centre's pairs.
#ifndef D4_VFX_PAIR_screenCut
#define D4_VFX_PAIR_screenCut 0
#endif
#ifndef D4_VFX_PAIR_screenEdge
#define D4_VFX_PAIR_screenEdge 0
#endif
#ifndef D4_VFX_PAIR_ripple
#define D4_VFX_PAIR_ripple 0
#endif

/// Where the combined death screen keeps its uv0, about whose centre its layers turn.
struct VfxDeathCombinedLayout
{
    [ForceInline] static float2 uv0(Interpolants i) { return i.texcoord7().xy; }
};

namespace diablo4::deathcombined
{
/// The layers' scrolls a second: the inner layer's radius, both layers' turns, the outer
/// layer's radius.
static const float kRadiusScroll = 0.05;
static const float kTurnScroll = 0.02;
static const float kLayerScroll = 0.01;
/// The inner layer's turns' tiling.
static const float kTurnTile = 4.0;
/// Noise 2's weight against noise 1, and the wisps' (folded).
static const float kBodyWeight = 5.0;
static const float kWispWeight = 1.45200014;
/// The dissolve's power; the glow noise's weight and power.
static const float kDissolvePower = 0.2;
static const float kGlowNoiseWeight = 0.2;
static const float kGlowNoisePower = 0.6;
/// The edge's weight, and the gain of the noise it keeps.
static const float kEdgeWeight = 0.2;
static const float kEdgeGain = 16.0;
/// The cut wisps' share of the alpha.
static const float kCutAlpha = 0.64;
/// The colour the gradient goes toward where the cut thins it, and the shade over both.
static const float3 kThinColor = float3(0.659223974, 0.781750977, 1.0);
static const float3 kShade = float3(0.50543201, 0.835528016, 1.0);
/// The edge gradient's tint.
static const float3 kEdgeTint = float3(0.0124776, 0.0215232018, 0.0318588018);
/// Keeps the edge's share finite where the alpha is 0.
static const float kShareEpsilon = 0.0001;
/// The edge's weight on the glow.
static const float kGlowEdge = 0.3;

/// vfxDeathScreenOffset on this program's pairs.
float2 offset(Interpolants i)
{
    float2 uv1 = vfxPair(i, D4_VFX_PAIR_distortion);
    float2 uv2 = vfxDeathScreenClamped(vfxPair(i, D4_VFX_PAIR_distortion2), matOn(UVdistortion2UClamped), matOn(UVdistortion2VClamped));
    float2 clamped1 = vfxDeathScreenClamped(uv1, matOn(UVdistortion1UClamped), matOn(UVdistortion1VClamped));
    float2 second = toSigned(sampleMapWith(vfx::distortionMap2, vfxNoiseSampler, uv2).xy);
    float2 first = toSigned(sampleMapWith(vfx::distortionMap1, vfxNoiseSampler, clamped1).xy);
    float2 again = toSigned(sampleMapWith(vfx::distortionMap1, vfxNoiseSampler, uv1).xy);
    float u = mat(UVDistortion1UStrength) * again.x + (mat(UVDistortion1UStrength) * first.x + mat(UVDistortion2UStrength) * second.x);
    float v = mat(UVDistortion1VStrength) * again.y + (mat(UVDistortion1VStrength) * first.y + mat(UVDistortion2VStrength) * second.y);
    return actor::vfxValues().y * float2(u, v);
}
} // namespace diablo4::deathcombined

/// `vfx_actor_unique_deathScreen_combined`.
public struct VfxDeathScreenCombined : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float2 offset = deathcombined::offset(i);
        float2 shapeOffset = offset * mat(UVDistortionShapeStrength);
        float2 dissolveOffset = offset * mat(UVDistortionDissolveStrength);
        float2 c = toSigned(VfxDeathCombinedLayout.uv0(i));
        float radius = sqrt(c.x * c.x + c.y * c.y);
        float halfTurns = atan2(c.y, c.x) * kInvPi;
        float t = scene::time();
        float radial = radius * 2.0 - t * deathcombined::kRadiusScroll;
        float2 inner = float2((radial + radius) * 2.0 + shapeOffset.x,
                              ((halfTurns + 0.5) + (angleTurns(c.y, c.x) - t * deathcombined::kTurnScroll) * deathcombined::kTurnTile) +
                                  shapeOffset.y);
        float layerRadius = radius * mat(DeathScreenLayer1Scale);
        float layerTurns = (mat(DeathScreenLayer1Scale) * 0.5) * halfTurns + 0.5;
        float layerRadial = layerRadius - t * deathcombined::kLayerScroll;
        float2 outer = float2((layerRadial + layerRadius) + shapeOffset.x,
                              (layerTurns + shapeOffset.y) + (layerTurns - t * deathcombined::kTurnScroll) * 2.0);
        float2 rc = toSigned(vfxPair(i, D4_VFX_PAIR_ripple));
        float2 ripple = vfxDeathScreenScrolled(float2(sqrt(rc.x * rc.x + rc.y * rc.y), angleTurns(rc.y, rc.x)),
                                               float2(mat(PolarUVSDeathScreenRippleUScrollSpeed), mat(PolarUVSDeathScreenRippleVScrollSpeed)),
                                               float2(mat(Mask1UScale), mat(Mask1VScale)));

        float dissolve = sampleMapWith(vfx::dissolveMap, vfxNoiseSampler, dissolveOffset + vfxPair(i, D4_VFX_PAIR_dissolve)).x;
        float glowNoise = sampleMapWith(vfx::alpha2Map, vfxNoiseSampler, dissolveOffset + vfxPair(i, D4_VFX_PAIR_alpha2)).x;
        float noise2 = sampleMapWith(vfx::alpha2Map, vfxNoiseSampler, float2(inner.x - radial, inner.y)).x;
        float noise1 = sampleMapWith(vfx::shapeMap, vfxNoiseSampler, outer).x;
        float wisps = saturate((vfxPolarReadAt(vfx::screenWispMap, vfxNoiseSampler, inner, inner).x * deathcombined::kWispWeight) *
                               vfxPolarReadAt(vfx::screenWispMap, vfxNoiseSampler, outer, outer).x);
        float mask = sampleMapWith(vfx::rippleMaskMap, vfxShapeSampler, ripple).x * mat(Mask1Strength);
        float eaten = saturate(powExp2(dissolve, deathcombined::kDissolvePower));
        float bodyU = saturate(saturate((noise2 * deathcombined::kBodyWeight) * noise1) * (1.0 - eaten) + mask);
        float glowEaten = saturate(powExp2(glowNoise * deathcombined::kGlowNoiseWeight, deathcombined::kGlowNoisePower));
        float wispU = saturate(wisps * (1.0 - glowEaten) + mask);
        float edgeKeep = 1.0 - sampleMapWith(vfx::screenEdgeMap, rampSampler, vfxPair(i, D4_VFX_PAIR_screenEdge)).x;
        float cut = wispU * saturate(1.0 - sampleMapWith(vfx::screenCutMap, rampSampler, vfxPair(i, D4_VFX_PAIR_screenCut)).x);
        float edged = saturate((saturate(edgeKeep * deathcombined::kEdgeWeight) * deathcombined::kEdgeGain) * bodyU);
        float cutAlpha = saturate(cut * deathcombined::kCutAlpha);
        float alphaShaped = (1.0 - cutAlpha) * edged + cutAlpha;

        float3 gradient = sampleMapWith(vfx::gradientMap, rampSampler, float2(wispU, mat(ColorGradientV))).xyz;
        float3 thinned = ((deathcombined::kThinColor - gradient) * (1.0 - cut) + gradient) * deathcombined::kShade;
        float3 edgeColor = sampleMapWith(vfx::edgeGradientMap, rampSampler, float2(bodyU, 0.0)).xyz * deathcombined::kEdgeTint;
        float3 color = (edgeColor - thinned) * (edged / (alphaShaped + deathcombined::kShareEpsilon)) + thinned;
        float spark = saturate((sampleMapWith(vfx::shapeMap, vfxNoiseSampler, inner).x * 2.0) *
                               sampleMapWith(vfx::shapeMap, vfxNoiseSampler, float2(outer.x + layerRadial, outer.y)).x);
        float sparkGlow = sampleMapWith(vfx::gradientMap, rampSampler, float2(spark, 0.0)).x * mat(EmissiveMultiplier);
        float base = gradient.x * 0.5;
        float glow = ((edgeKeep * deathcombined::kGlowEdge) * spark) * (sparkGlow - base) + base;

        float exposure = viewExposure();
        float3 exposed = matOn(ExposureCompensationEnabled) ? color / exposure : color;
        return float4((scene::emissionScale() * glow) * exposed + exposed, (i.color0().w * i.color1().x) * alphaShaped);
    }
};
