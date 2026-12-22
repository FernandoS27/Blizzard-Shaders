// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The spiritborn ruler's colour pass (pass 1 of `vfx_actor_unique_spiritborn_ruler` and
// `sprint_cat_spectral`), drawn over graphs/vfx/actor_spectral.slang's fog and alpha. The same
// distorted noises, shapes, dissolve, fresnel and soft-lit glow make its alpha; its colour is a
// gradient along the ghost's shape, an iridescent one shifted by a rim and noise 2 taking its
// place away from the fresnel, and the iridescence's brightest channel adds to the glow.

#include "prelude.slangh"

__include "graphs/vfx/actor_spectral";

namespace diablo4::spectralcolor
{
/// The CBMatTex rows of noise 2's (also the iridescence's) and the emissive mask's transforms;
/// noise 1 and the dissolve keep the spectral pass's.
static const uint kNoise2Row = 4;
static const uint kEmissiveRow = 44;
} // namespace diablo4::spectralcolor

/// VfxSpectralLayout's interpolants with this pass's pairs: the albedo's is gone and the colour
/// mask's is last.
struct VfxSpectralColorLayout
{
    [ForceInline] static float2 pair(Interpolants i, int j) { return vfxPackedPair(i, 11, j); }
    [ForceInline] static float2 normal(Interpolants i) { return pair(i, 3); }
    [ForceInline] static float2 tint(Interpolants i) { return pair(i, 10); }
    [ForceInline] static float2 colorMask(Interpolants i) { return pair(i, 22); }
    static float2 distortion1(Interpolants i)
    {
        float set = mat(ZSwitchUVsetsUVDistortion1);
        return set == UvSet.First ? pair(i, 9) : set == UvSet.Second ? pair(i, 12) : float2(0.0, 0.0);
    }
    static float2 distortion2(Interpolants i)
    {
        float set = mat(ZSwitchUVsetsUVDistortion2);
        return set == UvSet.First ? pair(i, 11) : set == UvSet.Second ? pair(i, 13) : float2(0.0, 0.0);
    }
    static float2 shape(Interpolants i) { return mat(ZSwitchUVsetsAlpha1) == UvSet.Second ? pair(i, 16) : pair(i, 14); }
    static float2 alpha2(Interpolants i) { return mat(ZSwitchUVsetsAlpha1) == UvSet.Second ? pair(i, 19) : pair(i, 18); }
    static float2 emissive(Interpolants i)
    {
        float select = mat(EmissiveUVSelect);
        float2 around = actor::boundsCylinderUv(float4(VfxSpectralLayout.objectPosition(i), 1.0));
        return select == VeilUv.Second ? pair(i, 21) : select == VeilUv.BoundsCylinder ? around : pair(i, 20);
    }
    /// The iridescence's noise: uv0, or the bounds' turned cylinder.
    static float2 iridescence(Interpolants i)
    {
        float2 around = heroCylinderUv(VfxSpectralLayout.objectPosition(i));
        return mat(CustomGradientIridescentUVType) == MapUv.BoundsCylinder ? around : i.texcoord8().xy;
    }
};

/// The spectral colour pass: the ghost's colour, glow and alpha.
public struct VfxActorSpectralColor : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float3 values = actor::vfxValues();
        float2 map2 = toSigned(sampleMapWith(vfx::distortionMap2, vfxNoiseSampler, VfxSpectralColorLayout.distortion2(i)).xy);
        float2 map1 = toSigned(sampleMapWith(vfx::distortionMap1, vfxNoiseSampler, VfxSpectralColorLayout.distortion1(i)).xy);
        float2 sum = float2(mat(UVDistortion1UStrength) * map1.x + mat(UVDistortion2UStrength) * map2.x,
                            mat(UVDistortion1VStrength) * map1.y + mat(UVDistortion2VStrength) * map2.y);
        float2 offset = (mat(UVDistortionGlobalStrength) * values.y) * sum;

        // The alpha's maps; the shapes share the damage ramp's sampler.
        float2 dissolveUv = VfxSpectralLayout.dissolve(i) + float2(mat(DissolveMaskUVOffsetX), mat(DissolveMaskUVOffsetY));
        dissolveUv = heroVfxMove(spectral::kDissolveRow, dissolveUv, mat(UVDistortionDissolveStrength) * offset);
        float dissolveMap = sampleMapWith(vfx::dissolveMap, vfxNoiseSampler, dissolveUv).x;
        float2 noise2Uv = VfxSpectralLayout.noise(i, mat(Noise2UVSelect), 2, 4, spectralcolor::kNoise2Row);
        float noise2 = sampleMapWith(vfx::noiseMap2, vfxNoiseSampler, noise2Uv + offset * mat(UVDistortionNoise2Strength)).x;
        float2 noise1Uv = VfxSpectralLayout.noise(i, mat(Noise1UVSelect), 0, 1, spectral::kNoise1Row);
        float noise1 = sampleMapWith(vfx::noiseMap1, vfxNoiseSampler, noise1Uv + offset * mat(UVDistortionNoise1Strength)).x;
        float2 shapeOffset = offset * mat(UVDistortionShapeStrength);
        float alpha2 = sampleMapWith(vfx::alpha2Map, rampSampler, VfxSpectralColorLayout.alpha2(i) + shapeOffset).x;
        float shape = vfx::shapeMap.SampleBias(rampSampler, VfxSpectralColorLayout.shape(i) + shapeOffset, scene::mipBias() - 2.0).x;

        // The fresnel off the normal map, which the vertex's rim lets the distortion move.
        float3 v = -i.viewPosition();
        v = normalize(normalize(v));
        float2 normalUv = offset * (VfxSpectralLayout.rim(i) * spectral::kRimDistortion) + VfxSpectralColorLayout.normal(i);
        float3 n = normalize(tangentToView(unpackNormal(sampleMap(normal, normalUv).xy), i));
        float nDotV = dot(v, n);
        float facing = (1.0 - nDotV) - (abs(nDotV) - nDotV) * (matOff(FresnelDoubleSided) ? 0.0 : 1.0);
        float fresnel = invertBy(saturate(powExp2(facing, mat(FresnelPower)) * mat(FresnelSlope)), asSwitch(mat(FresnelInverse)));
        float fresnelGlow = invertBy(saturate(powExp2(facing, mat(FresnelPowerEmissive))), asSwitch(mat(FresnelInverseEmissive)));

        // The ghost's shape, dissolved and, for the gradient, whole.
        float shapes = shape * alpha2;
        float noise = saturate((towardOne(noise1, mat(Noise1AlphaLerpToWhite)) * towardOne(noise2, mat(Noise2AlphaLerpToWhite))) *
                               mat(AlphaNoiseMultiplier));
        float dissolve = vfx::uberDissolve(mat(AlphaDissolve) * VfxLayout.dissolveAmount(i), dissolveMap);
        float dissolved = saturate((noise * shapes) * mat(AlphaShapeNoiseMultiplier)) * dissolve;
        float whole = saturate((mat(AlphaShapeNoiseMultiplier) * shapes) * saturate((noise1 * noise2) * mat(AlphaNoiseMultiplier)));

        // The iridescence, by the vertex normal's rim and noise 2's map.
        float2 shiftUv = matTexTransform(spectralcolor::kNoise2Row, VfxSpectralColorLayout.iridescence(i));
        float shift = sampleMap(vfx::noiseMap2, shiftUv).x;
        float rim = powExp2(1.0 - dot(v, normalize(i.viewNormal())), mat(IridescentFresnelPower));
        float along = mat(GradientShiftStrength) * (rim + shift * mat(GradientNoiseStrength));
        float3 iridescent = sampleMap(vfx::gradientMap, float2(along, along)).xyz;

        float under = 1.0 - mat(ColorGradientV) * values.z;
        float colorMask = sampleMap(vfx::colorMaskMap, VfxSpectralColorLayout.colorMask(i)).x;
        float2 gradient = float2(((dissolved - whole) * mat(ColorDissolveInfluence) + whole) * fresnel,
                                 (colorMask - under) * mat(ColorMaskAmountOnGradientV) + under);
        float3 color = sampleMapWith(vfx::colorMap, gradientSampler, gradient).xyz;
        color = (color - iridescent) * (1.0 - fresnel) + iridescent;
        color = matOn(UseVertexColor) ? color * i.color0().xyz : color;
        float3 recolored = vfxRecolor<VfxActorSkinned>(color * mat(ColorGlobalTint).xyz);

        float tint = sampleMap(vfx::emissiveTintMap, VfxSpectralColorLayout.tint(i)).x;
        float2 emissiveUv = heroVfxMove(spectralcolor::kEmissiveRow, VfxSpectralColorLayout.emissive(i),
                                        mat(UVDistortionEmissiveMapStrength) * offset);
        float mask = sampleMap(emissiveMaskMap, emissiveUv).x;
        float glow = (fresnelGlow + mat(FresnelAddEmissive)) + values.x * spectral::softLight(tint, mask);

        float body = fresnel * dissolved;
        float glowAlpha = powExp2(saturate(glow), mat(EmissiveAlphaContributionSlope)) * mat(EmissiveAlphaContribution);
        float shaped = (glowAlpha + body) + (spectral::band(body) >= ditherThreshold(i.position().xy) ? 1.0 : 0.0);
        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        float exposure = viewExposure();
        float alpha = vfxBlendAlpha(i, shaped, gap, exposure);
        float3 lit = vfxBlendColor(recolored, shaped, glow + rgbToHsv(iridescent).z, exposure);
        return float4(VfxBlendFogPlain.apply(i, lit), alpha);
    }
};
