// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Akarat's golden ghost's hair (V5 round 5, fork T2): `akarat_goldenGhost_hair`, a metal whose
// colour is read off a gradient (along the noises, down by the albedo's darkness where the
// occlusion falls), lit by its specular alone (nodes/vfx/actor_lighting_metal.slang), glowing
// in that colour, then fogged with the volumes. Its alpha is two noises pushed by the
// distortion and phased by the sway map (the vertex program's), lifted by a third, masked by
// the sway map's blue and the albedo's alpha, smoothed, and dissolved as the golden ghost's
// (graphs/vfx/actor_golden_ghost.slang). The UV pairs are packed from TEXCOORD8
// (D4_VFX_PAIR_<role>); the object position is TEXCOORD7's. Root: roots/vfx/particle_ps.slang.

#include "prelude.slangh"

__include "graphs/vfx/actor_golden_ghost";

#ifndef D4_VFX_PAIR_sway
#define D4_VFX_PAIR_sway 0
#endif
#ifndef D4_VFX_PAIR_alphaNoise
#define D4_VFX_PAIR_alphaNoise 0
#endif

namespace diablo4::goldenhair
{
/// The sway map's green, the hair's phase, shifts the noises' UVs by this.
static const float kPhaseShift = 3.17;
/// The sway map's blue, by this, saturated, masks the alpha.
static const float kSwayMaskGain = 20.0;
/// The colour gradient's u is the noises' product to this power; its v is the albedo's darkness
/// by this, times the occlusion's tilt.
static const float kGradientPower = 0.3;
static const float kGradientDarkness = -0.7;
} // namespace diablo4::goldenhair

/// The hair's pairs and object position.
public struct GoldenHairUvs
{
    float3 objectPos;
    float2 sway, dissolve, dissolveAlt, noise1, noise2, alphaNoise, color, ao, normal, distortion, roughness;
    [ForceInline] __init(Interpolants i)
    {
        objectPos = i.texcoord7().xyz;
        sway = vfxPair(i, D4_VFX_PAIR_sway);
        dissolve = vfxPair(i, D4_VFX_PAIR_dissolve);
        dissolveAlt = vfxPair(i, D4_VFX_PAIR_dissolveAlt);
        noise1 = vfxPair(i, D4_VFX_PAIR_noise1);
        noise2 = vfxPair(i, D4_VFX_PAIR_noise2);
        alphaNoise = vfxPair(i, D4_VFX_PAIR_alphaNoise);
        color = vfxPair(i, D4_VFX_PAIR_color);
        ao = vfxPair(i, D4_VFX_PAIR_ao);
        normal = vfxPair(i, D4_VFX_PAIR_normal);
        distortion = vfxPair(i, D4_VFX_PAIR_distortion);
        roughness = vfxPair(i, D4_VFX_PAIR_roughness);
    }
};

/// The hair: the noises' product, its alpha shape smoothed and dissolved; a metal of the
/// gradient's colour, glowing by Cloud Emissive Multiplier 1 over the exposure.
public struct VfxGoldenGhostHair : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        GoldenHairUvs uv = GoldenHairUvs(i);
        float3 P = i.viewPosition();
        float2 distortion = toSigned(sampleMap(vfx::hairDistortionMap, uv.distortion).xy);
        float4 sway = sampleMap(vfx::hairSwayMap, uv.sway);
        float phase = sway.y * goldenhair::kPhaseShift;
        float2 shift = float2(mat(UVDistortionGlobalStrength) * distortion.x, mat(UVDistortionGlobalStrength) * distortion.y);

        float3 frame = goldenghost::cylinderFrame(uv.objectPos);
        float noise1 = sampleMap(vfx::hairNoiseMap1, (phase + uv.noise1) + shift).x;
        float noise2 = sampleMap(vfx::hairNoiseMap2, (phase + uv.noise2) + shift).x;
        float turns = angleTurns(toSigned(frame.y), toSigned(frame.x));
        float down = 1.0 - frame.z;
        float2 wrapGrad = float2(seamlessTurns(turns), down);
        float noise = saturate((noise1 * mat(AlphaNoiseMultiplier)) * noise2);
        float softness = vfxBlendSoftness(forward::depthGap(P.z, i.position().xy));

        float source = mat(AlphaDissolveUVSource);
        float2 dissolveUv = source == goldenghost::DissolveUv.First ? uv.dissolveAlt
                          : source == goldenghost::DissolveUv.BoundsCylinder ?
                                matTexTransform(D4_MATTEX_GOLDEN_DISSOLVE, float2(turns, down))
                          : uv.dissolve;
        float2 dissolveGrad = source == goldenghost::DissolveUv.First ? uv.dissolveAlt
                            : source == goldenghost::DissolveUv.BoundsCylinder ? wrapGrad
                            : uv.dissolve;
        float bias = matOn(InvertXAxisBias) ? frame.z : down;
        float map = goldenghost::sampleAlong(vfx::dissolveMap, dissolveUv, dissolveGrad);
        float lifted = sampleMap(vfx::hairAlphaNoiseMap, uv.alphaNoise).x;
        float dissolve = vfx::uberDissolve((mat(AlphaDissolve) * i.color0().x) * softness,
                                           (bias - map) * mat(AlphaDissolveXAxisBiasAmount) + map);

        float4 base = sampleMap(albedo, uv.color + shift);
        float aoTilt = (sampleMap(ao, uv.ao + shift).x - 1.0) * mat(EnvAOInfluence);
        float shape = saturate((saturate((noise - 0.5) + lifted) * saturate(sway.z * goldenhair::kSwayMaskGain)) * base.w);
        float2 gradientUv = float2(powExp2(lifted * noise, goldenhair::kGradientPower),
                                   ((1.0 - base.x) * goldenhair::kGradientDarkness) * aoTilt);
        float glow = mat(CloudEmissiveMultiplier1) / viewExposure();
        float3 N = VfxLitFacingAlways.turn(normalize(tangentToView(unpackNormal(sampleMap(normal, uv.normal).xy), i)), i);
        float alpha = saturate((((shape * shape) * dissolve) * (3.0 - shape * 2.0)) * mat(AlphaBrightnessGlobal)); // formula: smoothstep
        float rough = saturate(sampleMap(roughness, uv.roughness).x);
        float3 f0 = saturate(sampleMapWith(vfx::gradientMap, rampSampler, gradientUv).rgb);

        pixellight::Pixel px = metallight::pixel(P, N, normalize(-P), f0, rough);
        float3 lit = metallight::shade(px, saturate(aoTilt + 1.0), f0 * glow, passSampler3);
        // The fog volumes' far depth shares the exposure's sampler.
        return float4(forward::foggedVolumes(lit, P, i.fog().x, VfxForwardLayout.fogDensity(i), i.position().xy, passSampler1,
                                             exposureSampler),
                      alpha);
    }
};
