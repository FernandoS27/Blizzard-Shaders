// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Akarat's golden ghost's colour, over the dark veil its first pass lays
// (graphs/vfx/actor_golden_ghost.slang, whose noise around the bounds and dissolve these
// repeat): a metal coloured along a gradient by that noise, with two layers of sparkles set
// under it by their parallax and a rim, glowing by all of them, lit by its specular alone
// (nodes/vfx/actor_lighting_metal.slang), then fogged with the volumes. The UV pairs are packed
// from TEXCOORD8 (D4_VFX_PAIR_<role>); the object position is TEXCOORD7's. Root:
// roots/vfx/particle_ps.slang.

#include "prelude.slangh"

__include "graphs/vfx/actor_golden_ghost";

#ifndef D4_VFX_PAIR_sparkle1
#define D4_VFX_PAIR_sparkle1 0
#endif
#ifndef D4_VFX_PAIR_sparkle2
#define D4_VFX_PAIR_sparkle2 0
#endif

namespace diablo4::goldenveil
{
/// What a sparkle's phase is by, in the first layer and in the second, and the first's share of
/// Sparkle Speed.
static const float kPhase1 = 12.56;
static const float kPhase2 = 6.24;
static const float kSpeed1 = 0.37;
/// Its twinkle's sharpness, and the phase's pull on where it starts.
static const float kSparklePower = 3.0;
static const float kSparkleFloor = -4.0;
/// The rim's glow is a quarter of its power's; the emissive mask's by this.
static const float kRimScale = 0.25;
static const float kMaskGlow = 150.0;

/// A sparkle map's red (@p map), twinkling with @p clock: its green is its phase, by @p turns.
float sparkle(float4 map, float clock, float turns)
{
    float s = saturate((map.y * kSparkleFloor - 1.0) + (1.0 - map.y * -2.0) * (sin(clock + map.y * turns) + 1.0));
    return powExp2(s, kSparklePower) * map.x;
}

/// How far the sparkles' UVs slide at @p depth under the surface: along the view in the tangent
/// frame, none where the view meets the surface half way (@p facing 0.5).
float2 parallax(Interpolants i, float facing, float depth)
{
    float3 toEye = -i.viewPosition();
    float3 N = i.viewNormal();
    float4 T = i.viewTangent();
    float3 across = cross(N, T.xyz);
    float3 bitangent = across * T.w;
    // The handedness goes onto the view first, as the game's compiler ordered it.
    float3 view = float3(mad(T.z, toEye.z, mad(T.y, toEye.y, T.x * toEye.x)),
                         mad(bitangent.z, toEye.z, mad(bitangent.y, toEye.y, (T.w * toEye.x) * across.x)),
                         mad(N.z, toEye.z, mad(N.y, toEye.y, N.x * toEye.x)));
    return ((depth * (facing - 0.5)) * view.xy) * rsqrt(dot(view, view));
}
} // namespace diablo4::goldenveil

/// The coloured ghost's pairs and object position.
public struct GoldenVeilUvs
{
    float3 objectPos;
    float2 glow, dissolve, dissolveAlt, color, ao, normal, distortion, sparkle1, sparkle2;
    [ForceInline] __init(Interpolants i)
    {
        objectPos = i.texcoord7().xyz;
        glow = vfxPair(i, D4_VFX_PAIR_emissive);
        dissolve = vfxPair(i, D4_VFX_PAIR_dissolve);
        dissolveAlt = vfxPair(i, D4_VFX_PAIR_dissolveAlt);
        color = vfxPair(i, D4_VFX_PAIR_color);
        ao = vfxPair(i, D4_VFX_PAIR_ao);
        normal = vfxPair(i, D4_VFX_PAIR_normal);
        distortion = vfxPair(i, D4_VFX_PAIR_distortion);
        sparkle1 = vfxPair(i, D4_VFX_PAIR_sparkle1);
        sparkle2 = vfxPair(i, D4_VFX_PAIR_sparkle2);
    }
};

/// The coloured ghost. The noise around the bounds, whitened across the object, by the occlusion
/// is its veil: the gradient's u, the sparkles' depth and the alpha's weight.
public struct VfxGoldenGhostColor : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        GoldenVeilUvs uv = GoldenVeilUvs(i);
        float3 P = i.viewPosition();
        float3 V = normalize(-P);
        float time = scene::time();

        float3 onCylinder = goldenghost::cylinderFrame(uv.objectPos);
        float turns = angleTurns(toSigned(onCylinder.y), toSigned(onCylinder.x));
        float down = 1.0 - onCylinder.z;
        float2 wrapGrad = float2(seamlessTurns(turns), down);

        float3 across = (uv.objectPos - actor::boundsMin().xyz) / (actor::boundsMax().xyz - actor::boundsMin().xyz);
        float gradient = dot(across, float3(mat(ObjectSpaceGradientX), mat(ObjectSpaceGradientY), mat(ObjectSpaceGradientZ)));
        float white = saturate(mat(Noise1AlphaLerpToWhite) +
                               powExp2(gradient * 0.5 + 0.5, mat(ObjectSpaceGradientPower)) * mat(ObjectSpaceGradientScalar)) *
                      goldenghost::kWhiteReach;
        float3 viewNormal = tangentToView(unpackNormal(sampleMap(normal, uv.normal).xy), i);
        float2 noiseUv = float2((turns + time * mat(NoiseUScrollSpeed)) + mat(UVDistortionGlobalStrength) * toSigned(viewNormal.x),
                                (down + time * mat(NoiseVScrollSpeed)) + mat(UVDistortionGlobalStrength) * toSigned(viewNormal.y));
        float noise = goldenghost::sampleAlong(vfx::noiseMap1, noiseUv, wrapGrad);
        float smoke = white * (1.0 - noise) + noise;

        float softness = vfxBlendSoftness(forward::depthGap(P.z, i.position().xy));
        float source = mat(AlphaDissolveUVSource);
        float2 dissolveUv = source == goldenghost::DissolveUv.First ? uv.dissolveAlt
                          : source == goldenghost::DissolveUv.BoundsCylinder ?
                                matTexTransform(D4_MATTEX_GOLDEN_DISSOLVE, float2(turns, down))
                          : uv.dissolve;
        float2 dissolveGrad = source == goldenghost::DissolveUv.First ? uv.dissolveAlt
                            : source == goldenghost::DissolveUv.BoundsCylinder ? wrapGrad
                            : uv.dissolve;
        float map = goldenghost::sampleAlong(vfx::dissolveMap, dissolveUv, dissolveGrad);
        float bias = matOn(InvertXAxisBias) ? onCylinder.z : down;
        float dissolve = vfx::uberDissolve((mat(AlphaDissolve) * i.color0().x) * softness,
                                           (bias - map) * mat(AlphaDissolveXAxisBiasAmount) + map);

        // The sparkles, under the surface by the smoke.
        float facing = abs(dot(V, i.viewNormal()));
        float2 slide = goldenveil::parallax(i, facing, smoke * mat(EnvPomHeight));
        float sparkles =
            goldenveil::sparkle(sampleMap(vfx::veilSparkleMap2, float2(uv.sparkle2.x - slide.x, slide.y + uv.sparkle2.y)),
                                time * mat(SparkleSpeed), goldenveil::kPhase2) +
            goldenveil::sparkle(sampleMap(vfx::veilSparkleMap1, float2(uv.sparkle1.x - slide.x, slide.y + uv.sparkle1.y)),
                                (mat(SparkleSpeed) * goldenveil::kSpeed1) * time, goldenveil::kPhase1);
        float nebula = powExp2(saturate(sparkles * facing), mat(NebulaPower));

        float edge = 1.0 - abs(dot(normalize(V), normalize(i.viewNormal())));
        float rim = powExp2(edge, mat(FresnelPowerEmissive)) * goldenveil::kRimScale;
        float rimmed = mat(EnvFresnelColor).w * rim;
        float veil = ((sampleMap(ao, uv.ao).x - 1.0) * mat(EnvAOInfluence) + 1.0) * smoke;

        float3 tint = lerp(sampleMapWith(vfx::gradientMap, rampSampler, float2(veil, rimmed)).rgb, mat(Color3).rgb, nebula);
        tint = lerp(tint, mat(EnvFresnelColor).rgb, rimmed);
        float tone = (lumaRec709(sampleMap(albedo, uv.color).rgb) - 1.0) * mat(ColorIntensity) + 1.0;
        float3 f0 = saturate(tone * tint);
        float2 thrown = mat(UVDistortionGlobalStrength) * toSigned(sampleMap(vfx::veilDistortionMap, uv.distortion).xy);
        float mask = sampleMap(emissiveMaskMap, thrown + uv.glow).x;
        float glow = (((mat(FresnelAddEmissive) * rim + veil * mat(CloudEmissiveMultiplier1)) +
                       mat(NebulaEmissiveIntensity) * nebula) + mask * goldenveil::kMaskGlow) / viewExposure();

        float rough = saturate(sampleMap(roughness, uv.glow).x);
        float3 N = VfxLitFacingTwoSided.turn(normalize(viewNormal), i);
        float3 lit = metallight::shade(metallight::pixel(P, N, V, f0, rough), 1.0, f0 * glow, passSampler3);
        float alpha = saturate(((veil * powExp2(edge, mat(FresnelPower))) * dissolve) * mat(AlphaBrightnessGlobal));
        // The fog volumes' far depth shares the exposure's sampler.
        return float4(forward::foggedVolumes(lit, P, i.fog().x, VfxForwardLayout.fogDensity(i), i.position().xy, passSampler1,
                                             exposureSampler),
                      alpha);
    }
};
