// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The unlit colour `actor_distortionSphere_uber` lays over the scene it bent (its pass 1; pass 0
// is graphs/screen/legacy_sphere.slang's VfxLegacySphereUber): the VFX uber's gradient colour and
// dissolve under the sphere's rim. Root: roots/vfx/particle_ps.slang.

#include "prelude.slangh"
__include "graphs/screen/legacy_masked";
__include "graphs/vfx/actor_rough_lit";
__include "graphs/vfx/sphere_lit";

/// Where its maps are read, pairs two to a TEXCOORD from 8, and the vertex's rim past them.
public struct VfxSphereUberLayout
{
    [ForceInline] public static float2 noise1(Interpolants i) { return i.texcoord8().xy; }
    [ForceInline] public static float2 noise2(Interpolants i) { return i.texcoord8().zw; }
    [ForceInline] public static float2 shape(Interpolants i) { return i.texcoord9().xy; }
    [ForceInline] public static float2 colorMask(Interpolants i) { return i.texcoord9().zw; }
    [ForceInline] public static float2 dissolve(Interpolants i) { return i.texcoord10().xy; }
    [ForceInline] public static float rim(Interpolants i) { return i.texcoord11().x; }
};

/// The rim by the shape and the two noises, cut by the dissolve (its amount fading over its own
/// soft distance), is its alpha and picks its colour along the gradient (the actor's row, moved by
/// the colour mask); recoloured as the skinned uber's, over the exposure where compensated, and
/// wet by Helltide's water.
public struct VfxSphereUber : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        float amount = (mat(AlphaDissolve) * VfxLayout.dissolveAmount(i)) * VfxLegacyPostDistortion.dissolveKept(gap);
        float dissolve = vfx::uberDissolve(amount, sampleMapWith(vfx::dissolveMap, vfxNoiseSampler, VfxSphereUberLayout.dissolve(i)).x);
        float noise2 = sampleMapWith(vfx::noiseMap2, vfxNoiseSampler, VfxSphereUberLayout.noise2(i)).x;
        float noise1 = sampleMapWith(vfx::noiseMap1, vfxNoiseSampler, VfxSphereUberLayout.noise1(i)).x;
        float noise = saturate((noise2 * mat(AlphaNoiseMultiplier)) * noise1);
        float shape = sampleMap(vfx::distortionSphereMask, VfxSphereUberLayout.shape(i)).x;
        float shaped = ((mat(AlphaShapeNoiseMultiplier) * VfxSphereUberLayout.rim(i)) * shape) * noise;
        float body = shaped * dissolve;

        float under = 1.0 - mat(ColorGradientV) * VfxActorSkinned.values(i).z;
        float colorMask = sampleMap(vfx::colorMaskMap, VfxSphereUberLayout.colorMask(i)).x;
        float2 gradient = float2(((body - shaped) * mat(ColorDissolveInfluence) + shaped) * shaped,
                                 (colorMask - under) * mat(ColorMaskAmountOnGradientV) + under);
        float3 tinted = vfxHostileTint(vfxTintedRecolor(i, sampleMapWith(vfx::colorMap, vfxShapeSampler, gradient).xyz));

        float exposure = viewExposure();
        float3 shown = matOn(ExposureCompensationEnabled) ? tinted / exposure : tinted;
        float3 sea = scene::helltideWaterColor();
        float3 wet = (((sea * vfx::kWaterDarken) * body + sea) - shown) * vfxWet() + shown;
        return float4(matOn(RecolorForHelltideWater) ? wet : shown, vfxRoughLitAlpha(i, body, exposure));
    }
};
