// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The lit chain lightning (V5 round 3, fork L1), `rope_blend_chainLightning`: the mesh rope's
// lightning (graphs/vfx/rope_mesh.slang) with its two alphas summed, read along the colour
// gradient, recoloured by the dye ramp's first colour and the hostile tint, and lit as a fully
// rough dielectric under what the dimming lights leave (roughlight::shadeDimmed,
// nodes/vfx/pixel_lighting_rough_dimmed.slang); no fog. The UV pairs are packed from TEXCOORD8
// (D4_VFX_PAIR_<role>). Root: roots/vfx/particle_ps.slang.

#include "prelude.slangh"

__include "graphs/vfx/actor";

#ifndef D4_VFX_PAIR_alphaMask
#define D4_VFX_PAIR_alphaMask 0
#endif

/// The chain lightning: the distortion maps move both alphas; their sum picks the gradient's
/// colour at the vertex's V; the mask over that sum, raised to a power the power map eases from
/// Alpha Dissolve Power Max to 1, makes the alpha; the vertex's glow is the emission.
public struct VfxRopeLightningLit : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        // The distortion maps share the frame's second sampler, the gradient its first.
        float2 map2 = toSigned(sampleMapWith(vfx::distortionMap2, passSampler2, vfxPair(i, D4_VFX_PAIR_distortion2)).xy);
        float2 map1 = toSigned(sampleMapWith(vfx::distortionMap1, passSampler2, vfxPair(i, D4_VFX_PAIR_distortion)).xy);
        float2 sum = float2(mat(UVDistortion1UStrength) * map1.x + mat(UVDistortion2UStrength) * map2.x,
                            mat(UVDistortion1VStrength) * map1.y + mat(UVDistortion2VStrength) * map2.y);
        float3 values = VfxRopeLayout.values(i);
        float2 offset = sum * values.y;
        float2 alpha1Uv = offset * mat(UVDistortionShapeStrength) + vfxPair(i, D4_VFX_PAIR_shape);
        float2 alpha2Uv = offset * mat(UVDistortionShape2Strength) + vfxPair(i, D4_VFX_PAIR_alpha2);
        alpha1Uv = matOn(Alpha1UvSpaceClamped) ? saturate(alpha1Uv) : alpha1Uv;
        alpha2Uv = matOn(Alpha2UvSpaceClamped) ? saturate(alpha2Uv) : alpha2Uv;
        float bias = scene::mipBias() - 2.0;
        float alpha1 = vfx::shapeMap.SampleBias(vfxShapeSampler, alpha1Uv, bias).x;
        float alpha2 = vfx::alpha2Map.SampleBias(rampSampler, alpha2Uv, bias).x;
        float noise = saturate(alpha2 + alpha1);

        float gradientBias = scene::mipBias() - 4.0; // formula: two levels sharper than the alphas'
        float3 color = vfx::gradientMap.SampleBias(passSampler1, float2(noise, values.z), gradientBias).xyz *
                       i.color0().xyz;
        float3 albedo = saturate(vfxHostileTint(vfx::uberRecolorFirstDye(color)));

        float eased = sampleMap(vfx::lightningPowerMap, vfxPair(i, D4_VFX_PAIR_dissolve)).x * i.color0().x;
        float power = eased * (1.0 - mat(AlphaDissolvePowerMax)) + mat(AlphaDissolvePowerMax);
        float mask = sampleMapWith(vfx::lightningMaskMap, lightningMaskSampler, offset + vfxPair(i, D4_VFX_PAIR_alphaMask)).x;
        float powered = saturate(powExp2(mask * noise, power));
        float exposure = viewExposure();
        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        float alpha = saturate((forward::softFade(gap, mat(AlphaSoftDistance)) * forward::exposureAlpha(exposure)) * powered);
        alpha = forward::thresholded(saturate(alpha * mat(AlphaBrightnessGlobal)) * i.color0().w);

        float glow = mat(RemotePlayerAlphaFadeValue) * (values.x / exposure);
        float3 P = i.viewPosition();
        pixellight::Pixel px = pixellight::pixel(P, normalize(i.viewNormal()), normalize(-P), albedo, 0.0, 1.0);
        float epsilon = actor::effectSoftFalloff() > 0.0 ? vertexlight::kSoftFalloffEpsilon : vertexlight::kFalloffEpsilon;
        // The probes' cubes share the alpha 1's sampler.
        float3 lit = roughlight::shadeDimmed(px, albedo, true, albedo * glow, vfxShapeSampler, epsilon);
        return float4(lit, alpha * mat(RemotePlayerAlphaFadeValue));
    }
};
