// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The colour the stealthed werewolf lays over the scene it bent (`werewolf_stealth_`'s pass 1;
// pass 0 is graphs/screen/legacy_sphere.slang's VfxLegacySphereUber): the VFX uber's shape and
// dissolve in its gradient's colour, on a rough dielectric under the dimming lights
// (nodes/vfx/pixel_lighting_dielectric_dimmed.slang). Root: roots/vfx/particle_ps.slang.

#include "prelude.slangh"
__include "graphs/screen/legacy_masked";
__include "graphs/vfx/actor_blend_lit";
__include "graphs/vfx/legacy_lit";
__include "graphs/vfx/sphere_lit";

/// Where its maps are read, pairs two to a TEXCOORD from 8, and the vertex's fresnel past them.
public struct VfxWerewolfLayout
{
    [ForceInline] public static float2 normal(Interpolants i) { return i.texcoord8().xy; }
    [ForceInline] public static float2 noise1(Interpolants i) { return i.texcoord8().zw; }
    [ForceInline] public static float2 noise2(Interpolants i) { return i.texcoord9().xy; }
    [ForceInline] public static float2 shape(Interpolants i) { return i.texcoord9().zw; }
    [ForceInline] public static float2 colorMask(Interpolants i) { return i.texcoord10().xy; }
    [ForceInline] public static float2 dissolve(Interpolants i) { return i.texcoord10().zw; }
    [ForceInline] public static float fresnel(Interpolants i) { return i.texcoord11().x; }
};

/// What the werewolf glows by, before Emissive Multiplier.
static const float kWerewolfGlow = 0.2;

/// The shape by the two noises and the vertex's fresnel, cut by the dissolve (its amount fading
/// over its own soft distance), is its alpha; its colour the gradient's first column at the
/// actor's row, moved by the colour mask; recoloured as the skinned uber's.
public struct VfxWerewolfStealth : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float3 P = i.viewPosition();
        float gap = forward::depthGap(P.z, i.position().xy);
        float amount = (mat(AlphaDissolve) * VfxLayout.dissolveAmount(i)) * VfxLegacyPostDistortion.dissolveKept(gap);
        float dissolve = vfx::uberDissolve(amount, sampleMapWith(vfx::dissolveMap, vfxNoiseSampler, VfxWerewolfLayout.dissolve(i)).x);
        float noise2 = sampleMapWith(vfx::noiseMap2, vfxNoiseSampler, VfxWerewolfLayout.noise2(i)).x;
        float noise1 = sampleMapWith(vfx::noiseMap1, vfxNoiseSampler, VfxWerewolfLayout.noise1(i)).x;
        float noise = saturate((noise2 * mat(AlphaNoiseMultiplier)) * noise1);
        float shape = sampleMap(vfx::distortionSphereMask, VfxWerewolfLayout.shape(i)).x;
        float shaped = (shape * mat(AlphaShapeNoiseMultiplier)) * noise;
        float method = mat(ZSwitchActorFresnelAlphaMethod);
        shaped = method == FresnelMethod.None ? shaped
               : method == FresnelMethod.Fresnel ? VfxWerewolfLayout.fresnel(i) * shaped
               : 0.0;
        float body = shaped * dissolve;

        float under = 1.0 - mat(ColorGradientV) * VfxActorSkinned.values(i).z;
        float colorMask = sampleMap(vfx::colorMaskMap, VfxWerewolfLayout.colorMask(i)).x;
        float2 gradient = float2(0.0, (colorMask - under) * mat(ColorMaskAmountOnGradientV) + under);
        float3 recolored = vfxTintedRecolor(i, sampleMapWith(vfx::colorMap, vfxShapeSampler, gradient).xyz);
        float3 albedo = saturate(vfxWetTinted(recolored, body));

        float exposure = viewExposure();
        float3 n = vfxNormalIntensity(unpackNormal(sampleMap(vfx::normalMap, VfxWerewolfLayout.normal(i)).xy));
        pixellight::Pixel px = pixellight::pixel(P, normalize(tangentToView(n, i)), normalize(-P), albedo, 0.0,
                                                 vfxWetRoughness(1.0, body));
        float3 lit = dielectriclight::shadeDimmed(px, albedo, albedo * vfxExposedGlow(kWerewolfGlow, exposure), vfxNoiseSampler,
                                                  vfxLitFalloffEpsilon());
        // The fog volumes' far depth shares the exposure's sampler.
        return float4(forward::foggedVolumes(lit, P, i.fog().x, VfxForwardLayout.fogDensity(i), i.position().xy, passSampler1,
                                             exposureSampler),
                      vfxBlendAlpha(i, body, gap, exposure));
    }
};
