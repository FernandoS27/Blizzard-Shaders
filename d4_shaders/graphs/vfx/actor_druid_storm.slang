// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `vfx_actor_unique_druid_storm` (V5 round 3, fork L4): fork B's simply lit forward uber
// (graphs/vfx/actor_blend_simple_lit.slang) with a flash: value noise over time (two octaves,
// seeded per instance) on the flash mask (`202`) takes the colour toward Flash Color and scales
// the glow between Flash Emissive Floor and Ceiling. Root: roots/vfx/particle_ps.slang.

#include "prelude.slangh"

__include "graphs/vfx/actor_blend_simple_lit";

// The flash mask's pair.
#ifndef D4_VFX_PAIR_flash
#define D4_VFX_PAIR_flash 0
#endif

/// The storm's own interpolant: the instance's flash seed, after its values [inferred].
struct VfxDruidStormLayout
{
    [ForceInline] static float flashSeed(Interpolants i) { return i.texcoord7().w; }
};

namespace diablo4::druidstorm
{
/// The value noise's hash: the sine of the cell's dot with this, by the scale, fractional.
static const float2 kHashStep = float2(12.9898, 78.233);
static const float kHashScale = 43758.5453;

float hash(float a, float b) { return frac(sin(dot(float2(a, b), kHashStep)) * kHashScale); }

/// One octave of the value noise along the diagonal at @p at: the first cell's value with the
/// cross term (lead), and the rise toward the far corner (rise).
struct Octave
{
    float lead;
    float rise;
};

Octave octave(float at)
{
    float cell = floor(at);
    float next = cell + 1.0;
    float u = smoothCurve(frac(at));
    float h00 = hash(cell, cell), h01 = hash(cell, next), h10 = hash(next, cell), h11 = hash(next, next);
    Octave o;
    o.lead = ((1.0 - u) * u) * (h01 - h00) + h00;
    o.rise = ((h11 - h10) * u + (h10 - h00)) * u;
    return o;
}

/// The flash, 0..1: the noise at the instance's time (Flash Frequency a second, from its seed)
/// and at twice it (by half), to the Flash Threshold, on the flash mask.
float flash(Interpolants i)
{
    float t = scene::time() * mat(FlashFrequency) + VfxDruidStormLayout.flashSeed(i);
    Octave first = octave(t);
    Octave second = octave(t * 2.0);
    float n = ((first.lead + (second.lead + second.rise) * 0.5) + first.rise);
    return powExp2(saturate(n), mat(FlashThreshold)) * sampleMap(vfx::flashMask, vfxPair(i, D4_VFX_PAIR_flash)).x;
}
} // namespace diablo4::druidstorm

/// The druid's storm: fork B's VfxActorBlendSimpleLit (values @p A, noise @p N, distortion @p D,
/// the vertex fresnel's @p T, form @p S, back faces @p F) with the flash on the colour, before
/// the vertex's, and on the glow.
public struct VfxActorDruidStorm<A : IVfxActor, N : IVfxNoise, D : IVfxDistortion, T : IVfxTestedForm,
                                 S : IVfxSimpleForm, F : IVfxLitFacing> : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float3 values = A.values(i);
        float2 offset = D.offset<A>(i, values);
        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        VfxShape v = vfxBlendShape<N, D>(i, values, offset, vfxBlendSoftness(gap));
        float4 vertexFresnel = i.texcoord(D4_VFX_FRESNEL);
        float2 scale = T.fresnelColor(vertexFresnel);
        float2 gradient = vfxGradientClamp(float2(scale.x * v.gradient.x, v.gradient.y));
        float flash = druidstorm::flash(i);
        float glow = vfxGlow(S.mask(i, values), T.fresnelEmissive(vertexFresnel)) *
                     ((mat(FlashEmissiveCeiling) - mat(FlashEmissiveFloor)) * flash + mat(FlashEmissiveFloor));

        float2 colorUv = D.move(vfxPair(i, D4_VFX_PAIR_color), offset, mat(UVDistortionColorStrength));
        bool graded = mat(ZSwitchActorColorMethod) == ColorMethod.Gradient;
        float3 color = sampleMapWith(vfx::colorMap, vfxNoiseSampler, graded ? gradient : colorUv).xyz;
        color = graded ? color : scale.y * color;
        color = (mat(FlashColor).xyz - color) * (mat(FlashColorWeight) * flash) + color;
        color = matOn(UseVertexColor) ? color * i.color0().xyz : color;
        float3 recolored = vfxRecolor<A>(color * mat(ColorGlobalTint).xyz);

        float unlit = saturate((v.shape * mat(AlphaShapeNoiseMultiplier)) * vfxAlphaNoise<N>(v)) * v.dissolve;
        float shaped = unlit * T.fresnelAlpha(vertexFresnel);
        float exposure = viewExposure();
        float alpha = vfxBlendAlpha(i, shaped, gap, exposure);

        float glowExposed = glow * mat(EmissiveMultiplier);
        float emission = (matOn(ExposureCompensationEnabled) ? glowExposed / exposure : glowExposed) *
                         mat(RemotePlayerAlphaFadeValue);
        float3 tinted = vfxHostileTint(recolored);
        float3 sea = scene::helltideWaterColor();
        float3 albedo = saturate(matOn(RecolorForHelltideWater) ?
                                     ((sea - tinted) + (sea * vfx::kWaterDarken) * shaped) * vfxWet() + tinted : tinted);

        float3 P = i.viewPosition();
        float3 lit = S.shade(i, F.turn(S.normal<D>(i, offset), i), albedo, emission);
        // The fog volumes' far depth shares the exposure's sampler.
        return float4(forward::foggedVolumes(lit, P, i.fog().x, VfxForwardLayout.fogDensity(i), i.position().xy, passSampler1,
                                             exposureSampler),
                      alpha);
    }
};
