// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The other lit forward trails (V5 round 2, fork T), lit per pixel as the lit trail is
// (graphs/vfx/trail_lit.slang, nodes/vfx/pixel_lighting.slang): `resurrect_trail_soulGlow`, the
// lit trail with its glow in a second target (roots/vfx/forward_glow_ps.slang), and
// `vfx_ropeOrTrail_blend_uber_lit_twoAlpha`, its shape blended with a second alpha.

#include "prelude.slangh"

__include "graphs/vfx/actor";
__include "graphs/vfx/trail_lit";

/// VfxTrailMapsConstant with the normal map on the material's sampler (`resurrect_trail_soulGlow`).
public struct VfxTrailMapsConstantMaterial : IVfxTrailMaps
{
    public static float glow<D : IVfxRopeDistortion>(Interpolants i, float2 offset)
    {
        return VfxRopeLayout.values(i).x;
    }
    public static float4 normal<D : IVfxRopeDistortion>(Interpolants i, float2 offset)
    {
        return sampleMap(vfx::normalMap, vfxRopeUv(i, mat(PerMeterUVNormal), D4_VFX_PAIR_normalPM, D4_VFX_PAIR_normal));
    }
    public static float roughness<D : IVfxRopeDistortion>(Interpolants i, float2 offset)
    {
        return saturate(mat(Roughness));
    }
};

/// The lit forward trail (VfxTrailLitForward) that also lays its emission, scaled by the
/// frame's, in the glow target.
public struct VfxTrailLitGlowForward<N : IVfxTrailNoise, D : IVfxRopeDistortion, C : IVfxRopeColor, Y : IVfxTrailDye,
                                     M : IVfxTrailMaps, A : IVfxTrailAlpha2, L : IVfxTrailLight> : IVfxForwardGlowGraph
{
    public static D4ForwardGlow evaluate(Interpolants i)
    {
        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        float2 offset = D.offset(i);
        float2 dissolveUv = vfxRopeUv(i, mat(PerMeterUVDissolveMask), D4_VFX_PAIR_dissolvePM, D4_VFX_PAIR_dissolve);
        float dissolveMap = sampleMapWith(vfx::dissolveMap, vfxNoiseSampler,
                                          D.move(dissolveUv, offset, mat(UVDistortionDissolveStrength))).x;
        float2 noise1Uv = vfxRopeUv(i, mat(PerMeterUVNoise1), D4_VFX_PAIR_noise1PM, D4_VFX_PAIR_noise1);
        float noise1 = N.first(sampleMapWith(vfx::noiseMap1, vfxNoiseSampler,
                                             D.move(noise1Uv, offset, mat(UVDistortionNoise1Strength))).x);
        float2 noise2Uv = vfxRopeUv(i, mat(PerMeterUVNoise2), D4_VFX_PAIR_noise2PM, D4_VFX_PAIR_noise2);
        float noise2 = N.second(N.sample(D.move(noise2Uv, offset, mat(UVDistortionNoise2Strength))));
        float2 shapeUv = vfxRopeUv(i, mat(PerMeterUVAlpha1), D4_VFX_PAIR_shapePM, D4_VFX_PAIR_shape);
        shapeUv = D.moveFused(shapeUv, offset, mat(UVDistortionShapeStrength));
        float shape = matOn(PerMeterUVAlpha1) ? sampleMapWith(vfx::shapeMap, d4Sampler0, shapeUv).x :
                                                sampleMapWith(vfx::shapeMap, rampSampler, shapeUv).x;
        portableClip(shape - kShapeCutoff);

        float facing = vfxRopeFacing(i);
        float colorFresnel = vfxRopeFresnel(facing, mat(FresnelPowerColor), mat(FresnelSlopeColor), mat(FresnelInverseColor));
        float dissolve = vfx::uberDissolve(forward::uberDissolveAmount(VfxLayout.dissolveAmount(i), gap), dissolveMap);
        float shaped = A.add(i, saturate((shape * N.shape(noise1, noise2)) * mat(AlphaShapeNoiseMultiplier)));
        float3 color = C.color<D>(i, offset, colorFresnel, shaped, dissolve);
        float3 recolored = vfxHostileTint(Y.recolor(color, shaped * dissolve));
        float3 albedo = saturate(recolored);

        float white1 = towardOne(noise1, mat(Noise1AlphaLerpToWhite));
        float white2 = towardOne(noise2, mat(Noise2AlphaLerpToWhite));
        float shapedAlpha = A.add(i, saturate((mat(AlphaShapeNoiseMultiplier) * shape) * N.alpha(white1, white2))) * dissolve;
        float alpha = shapedAlpha * vfxRopeFresnel(facing, mat(FresnelPower), mat(FresnelSlope), mat(FresnelInverse));
        float exposure = viewExposure();
        alpha = saturate((alpha * forward::exposureAlpha(exposure)) * forward::softFade(gap, mat(AlphaSoftDistance)));
        alpha = forward::thresholded(saturate(alpha * mat(AlphaBrightnessGlobal)) * i.color0().w);

        float glow = mat(RemotePlayerAlphaFadeValue) * (M.glow<D>(i, offset) / exposure);
        float3 n = vfx::normalIntensity(unpackNormal(M.normal<D>(i, offset).xy));
        float3 P = i.viewPosition();
        pixellight::Pixel px = pixellight::pixel(P, normalize(tangentToView(n, i)), normalize(-P), albedo,
                                                 saturate(mat(Metalness)), M.roughness<D>(i, offset));
        float3 emission = albedo * glow;
        float3 lit = L.shade(px, emission, recolored);
        float faded = alpha * mat(RemotePlayerAlphaFadeValue);
        D4ForwardGlow o;
        // The fog volumes' far depth shares the exposure's sampler.
        o.color = float4(forward::foggedVolumes(lit, P, i.fog().x, VfxForwardLayout.fogDensity(i), i.position().xy, passSampler1,
                                                exposureSampler),
                         faded);
        o.glow = float4(emission * scene::emissionScale(), faded);
        return o;
    }
};

/// The two-alpha lit trail (`vfx_ropeOrTrail_blend_uber_lit_twoAlpha`): the shape and a second
/// alpha (clamped on U or V at will), both read with a bias on the noise maps' sampler, blended
/// by a mask that also takes both noises toward white; no clip and no alpha fresnel; `_pbrTex`'s
/// emissive mask and normal map; Metalness 0 and Roughness 1, folded into its light
/// (nodes/vfx/pixel_lighting_rough.slang).
public struct VfxTrailTwoAlphaForward<D : IVfxRopeDistortion> : IVfxForwardGraph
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
        float noise2 = sampleMapWith(vfx::noiseMap2, vfxNoiseSampler, D.move(noise2Uv, offset, mat(UVDistortionNoise2Strength))).x;

        float bias = scene::mipBias() - 2.0;
        float2 shapeUv = vfxRopeUv(i, mat(PerMeterUVAlpha1), D4_VFX_PAIR_shapePM, D4_VFX_PAIR_shape);
        float shape = vfx::shapeMap.SampleBias(vfxNoiseSampler, D.move(shapeUv, offset, mat(UVDistortionShapeStrength)), bias).x;
        float2 alpha2Uv = vfxRopeUv(i, mat(PerMeterUVAlpha2), D4_VFX_PAIR_alpha2PM, D4_VFX_PAIR_alpha2);
        alpha2Uv = float2(matOn(Alpha2UClamped) ? saturate(alpha2Uv.x) : alpha2Uv.x,
                          matOn(Alpha2VClamped) ? saturate(alpha2Uv.y) : alpha2Uv.y);
        float alpha2 = vfx::alpha2Map.SampleBias(vfxNoiseSampler, D.move(alpha2Uv, offset, mat(UVDistortionShapeStrength)), bias).x;
        float blend = sampleMapWith(vfx::alphaBlendMask, alphaBlendSampler, vfxPair(i, D4_VFX_PAIR_alphaBlend)).x;
        float alphas = (shape - alpha2) * blend + alpha2;

        float facing = vfxRopeFacing(i);
        float colorFresnel = vfxRopeFresnel(facing, mat(FresnelPowerColor), mat(FresnelSlopeColor), mat(FresnelInverseColor));
        float dissolve = vfx::uberDissolve(forward::uberDissolveAmount(VfxLayout.dissolveAmount(i), gap), dissolveMap);
        float noise = towardOne(saturate((noise2 * mat(AlphaNoiseMultiplier)) * noise1), blend);
        float shaped = saturate((noise * alphas) * mat(AlphaShapeNoiseMultiplier));
        float3 color = VfxRopeColorGradient.color<D>(i, offset, colorFresnel, shaped, dissolve);
        float3 recolored = vfxHostileTint(vfx::uberRecolor(color, shaped * dissolve));
        float3 albedo = saturate(recolored);

        float white1 = towardOne(noise1, mat(Noise1AlphaLerpToWhite));
        float white2 = towardOne(noise2, mat(Noise2AlphaLerpToWhite));
        float white = towardOne(saturate((white1 * white2) * mat(AlphaNoiseMultiplier)), blend);
        float alpha = saturate((mat(AlphaShapeNoiseMultiplier) * alphas) * white) * dissolve;
        float exposure = viewExposure();
        alpha = saturate((alpha * forward::exposureAlpha(exposure)) * forward::softFade(gap, mat(AlphaSoftDistance)));
        alpha = forward::thresholded(saturate(alpha * mat(AlphaBrightnessGlobal)) * i.color0().w);

        float glow = mat(RemotePlayerAlphaFadeValue) * (VfxTrailMapsTextured.glow<D>(i, offset) / exposure);
        float3 n = vfx::normalIntensity(unpackNormal(VfxTrailMapsTextured.normal<D>(i, offset).xy));
        float3 P = i.viewPosition();
        pixellight::Pixel px = pixellight::pixel(P, normalize(tangentToView(n, i)), normalize(-P), albedo, 0.0, 1.0);
        // The soft falloff always (no actor's switch).
        float3 lit = roughlight::shade(px, albedo, albedo * glow, vfxNoiseSampler, vertexlight::kSoftFalloffEpsilon);
        // The fog volumes' far depth shares the exposure's sampler.
        return float4(forward::foggedVolumes(lit, P, i.fog().x, VfxForwardLayout.fogDensity(i), i.position().xy, passSampler1,
                                             exposureSampler),
                      alpha * mat(RemotePlayerAlphaFadeValue));
    }
};
