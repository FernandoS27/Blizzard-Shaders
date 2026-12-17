// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The VFX uber's forward trail (V3), `vfx_ropeOrTrail_blend_uber_unlit`: the G-buffer rope's
// maps, UV sets and recolour (graphs/vfx/actor.slang) under the forward tail. Its root is
// roots/vfx/particle_ps.slang.

#include "prelude.slangh"

__include "graphs/vfx/actor";

/// The forward trail: each map on its own or per-meter UV set, the colour and alpha fresnels
/// from the view, the uber's recolour along the shaped alpha, a soft edge against the scene,
/// the exposure's alpha and a threshold; its glow over its colour, then the fog.
public struct VfxTrailForward<N : IVfxNoise, D : IVfxRopeDistortion, C : IVfxRopeColor> : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        float2 offset = D.offset(i);
        float2 dissolveUv = vfxRopeUv(i, mat(PerMeterUVDissolveMask), D4_VFX_PAIR_dissolvePM, D4_VFX_PAIR_dissolve);
        float dissolveMap = sampleMapWith(vfx::dissolveMap, vfxNoiseSampler,
                                          D.move(dissolveUv, offset, mat(UVDistortionDissolveStrength))).x;
        float2 noise1Uv = vfxRopeUv(i, mat(PerMeterUVNoise1), D4_VFX_PAIR_noise1PM, D4_VFX_PAIR_noise1);
        float noise1 = sampleMapWith(vfx::noiseMap1, vfxNoiseSampler, D.move(noise1Uv, offset, mat(UVDistortionNoise1Strength))).x;
        float2 noise2Uv = vfxRopeUv(i, mat(PerMeterUVNoise2), D4_VFX_PAIR_noise2PM, D4_VFX_PAIR_noise2);
        float noise2 = N.sample(D.move(noise2Uv, offset, mat(UVDistortionNoise2Strength)));
        float2 shapeUv = vfxRopeUv(i, mat(PerMeterUVAlpha1), D4_VFX_PAIR_shapePM, D4_VFX_PAIR_shape);
        shapeUv = D.moveFused(shapeUv, offset, mat(UVDistortionShapeStrength));
        float shape = matOn(PerMeterUVAlpha1) ? sampleMapWith(vfx::shapeMap, d4Sampler0, shapeUv).x :
                                                sampleMapWith(vfx::shapeMap, rampSampler, shapeUv).x;
        portableClip(shape - kShapeCutoff);

        float facing = vfxRopeFacing(i);
        float colorFresnel = vfxRopeFresnel(facing, mat(FresnelPowerColor), mat(FresnelSlopeColor), mat(FresnelInverseColor));
        float dissolve = forward::uberDissolve(forward::uberDissolveAmount(VfxLayout.dissolveAmount(i), gap), dissolveMap);
        float shaped = saturate((shape * N.shape(noise1, noise2)) * mat(AlphaShapeNoiseMultiplier));
        float3 color = C.color<D>(i, offset, colorFresnel, shaped, dissolve);
        float3 base = vfxHostileTint(forward::uberRecolor(color, shaped * dissolve));

        float white1 = (1.0 - noise1) * mat(Noise1AlphaLerpToWhite) + noise1;
        float white2 = (1.0 - noise2) * mat(Noise2AlphaLerpToWhite) + noise2;
        float shapedAlpha = saturate((mat(AlphaShapeNoiseMultiplier) * shape) * N.alpha(white1, white2)) * dissolve;
        float alpha = shapedAlpha * vfxRopeFresnel(facing, mat(FresnelPower), mat(FresnelSlope), mat(FresnelInverse));
        float exposure = viewExposure();
        alpha = saturate((alpha * forward::exposureAlpha(exposure)) * forward::softFade(gap, mat(AlphaSoftDistance)));
        alpha = forward::thresholded(saturate(alpha * mat(AlphaBrightnessGlobal)) * i.color0().w);

        float3 rgb = base / exposure;
        float glow = mat(RemotePlayerAlphaFadeValue) * VfxRopeLayout.values(i).x;
        float3 lit = ((rgb * glow) * scene::emissionScale()) + rgb;
        // The trail's fog density is in TEXCOORD5.
        return float4(forward::fogged(lit, i.fog().x, i.texcoord5().x, i.viewPosition()),
                      alpha * mat(RemotePlayerAlphaFadeValue));
    }
};
