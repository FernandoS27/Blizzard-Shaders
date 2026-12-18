// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The spiritborn ruler's spectral pass (V5 round 3, fork L4): `vfx_actor_unique_spiritborn_ruler`
// and `sprint_cat_spectral`. It draws no colour of its own, only the fog in front of the actor,
// over an alpha that holds the ghost's shape: two noises, a shape, a second alpha and the
// dissolve on two distortion maps, a fresnel on its normal map, a glow (the emissive fresnel and
// the tint map soft-lit by the emissive mask) that adds its own share, and a dithered band where
// the alpha crosses its middle. The albedo's alpha weighs it, Ghost Prepass Alpha Boost lifts it.
// Its vertex half is graphs/vertex/vfx/actor_pairs_long.slang's; root roots/vfx/particle_ps.slang.

#include "prelude.slangh"

namespace diablo4::spectral
{
/// The CBMatTex rows of noise 1's, noise 2's, the emissive mask's and the dissolve's transforms.
static const uint kNoise1Row = 0;
static const uint kNoise2Row = 8;
static const uint kEmissiveRow = 48;
static const uint kDissolveRow = 52;
/// The rim (TEXCOORD23.x) moves the normal map's set by this share of the distortion.
static const float kRimDistortion = 0.02;
/// The alpha's band: a smoothstep up from kBandLow less one from kBandHigh, each over a
/// 1 / kBandSlope span.
static const float kBandLow = 0.125;
static const float kBandHigh = 0.625;
static const float kBandSlope = 4.0;
/// The soft light's lift of a dark base: the square root above kSoftLightKnee, else the
/// polynomial ((16 b - 12) b + 4) b.
static const float kSoftLightKnee = 0.25;

/// @p blend soft-lit over @p base (the W3C soft light).
float softLight(float base, float blend)
{
    float lifted = base > kSoftLightKnee ? sqrt(base) : ((base * 16.0 - 12.0) * base + 4.0) * base;  // formula
    return (blend > 0.5 ? (lifted - base) * toSigned(blend) : -((base * (1.0 - base)) * (1.0 - blend * 2.0))) + base;
}

/// 1 inside the alpha's middle band, 0 outside, eased at both edges.
float band(float alpha)
{
    float high = smoothCurve(saturate((alpha - kBandHigh) * kBandSlope));
    float low = smoothCurve(saturate((alpha - kBandLow) * kBandSlope));
    return low - high;
}
} // namespace diablo4::spectral

/// The spiritborn ruler's interpolants: the object point (TEXCOORD7), uv0 and uv1 (8, 9), the
/// vertex's rim (23.x), and the transforms' pairs two to an interpolant from TEXCOORD11. A set
/// that a switch picks has its uv0 pair and its uv1 pair; a distortion off reads at 0.
struct VfxSpectralLayout
{
    [ForceInline] static float2 pair(Interpolants i, int j) { return vfxPackedPair(i, 11, j); }
    [ForceInline] static float3 objectPosition(Interpolants i) { return i.texcoord7().xyz; }
    [ForceInline] static float rim(Interpolants i) { return i.texcoord23().x; }
    [ForceInline] static float2 albedo(Interpolants i) { return pair(i, 1); }
    [ForceInline] static float2 normal(Interpolants i) { return pair(i, 5); }
    [ForceInline] static float2 tint(Interpolants i) { return pair(i, 11); }
    static float2 dissolve(Interpolants i)
    {
        return mat(ZSwitchUVsetsUVDissolve) == UvSet.Second ? i.texcoord9().xy : i.texcoord8().xy;
    }
    static float2 distortion1(Interpolants i)
    {
        float set = mat(ZSwitchUVsetsUVDistortion1);
        return set == UvSet.First ? pair(i, 10) : set == UvSet.Second ? pair(i, 13) : float2(0.0, 0.0);
    }
    static float2 distortion2(Interpolants i)
    {
        float set = mat(ZSwitchUVsetsUVDistortion2);
        return set == UvSet.First ? pair(i, 12) : set == UvSet.Second ? pair(i, 14) : float2(0.0, 0.0);
    }
    static float2 shape(Interpolants i) { return mat(ZSwitchUVsetsAlpha1) == UvSet.Second ? pair(i, 17) : pair(i, 15); }
    static float2 alpha2(Interpolants i) { return mat(ZSwitchUVsetsAlpha1) == UvSet.Second ? pair(i, 20) : pair(i, 19); }
    /// A noise's set: its uv0 pair, its uv1 pair, or the bounds' turned cylinder through its
    /// transform (CBMatTex row @p row).
    static float2 noise(Interpolants i, float select, int first, int second, uint row)
    {
        float2 around = matTexTransform(row, heroCylinderUv(objectPosition(i)));
        return select == VeilUv.Second ? pair(i, second) : select == VeilUv.BoundsCylinder ? around : pair(i, first);
    }
    /// The emissive mask's set: its pairs, or the bounds' cylinder unturned.
    static float2 emissive(Interpolants i)
    {
        float select = mat(EmissiveUVSelect);
        float2 around = actor::boundsCylinderUv(float4(objectPosition(i), 1.0));
        return select == VeilUv.Second ? pair(i, 22) : select == VeilUv.BoundsCylinder ? around : pair(i, 21);
    }
};

/// The spectral pass: the fog's colour over the ghost's alpha.
public struct VfxActorSpectral : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float3 values = actor::vfxValues();
        float2 map2 = toSigned(sampleMapWith(vfx::distortionMap2, vfxNoiseSampler, VfxSpectralLayout.distortion2(i)).xy);
        float2 map1 = toSigned(sampleMapWith(vfx::distortionMap1, vfxNoiseSampler, VfxSpectralLayout.distortion1(i)).xy);
        float2 sum = float2(mat(UVDistortion1UStrength) * map1.x + mat(UVDistortion2UStrength) * map2.x,
                            mat(UVDistortion1VStrength) * map1.y + mat(UVDistortion2VStrength) * map2.y);
        float2 offset = (mat(UVDistortionGlobalStrength) * values.y) * sum;

        float3 v = -i.viewPosition();
        v = normalize(normalize(v));
        float2 normalUv = offset * (VfxSpectralLayout.rim(i) * spectral::kRimDistortion) + VfxSpectralLayout.normal(i);
        float3 n = normalize(tangentToView(unpackNormal(sampleMap(normal, normalUv).xy), i));
        float nDotV = dot(v, n);
        float facing = (1.0 - nDotV) - (abs(nDotV) - nDotV) * (matOff(FresnelDoubleSided) ? 0.0 : 1.0);
        float fresnelGlow = invertBy(saturate(powExp2(facing, mat(FresnelPowerEmissive))), asSwitch(mat(FresnelInverseEmissive)));
        float fresnel = invertBy(saturate(powExp2(facing, mat(FresnelPower)) * mat(FresnelSlope)), asSwitch(mat(FresnelInverse)));

        float tint = sampleMap(vfx::emissiveTintMap, VfxSpectralLayout.tint(i)).x;
        float2 emissiveUv = heroVfxMove(spectral::kEmissiveRow, VfxSpectralLayout.emissive(i),
                                        mat(UVDistortionEmissiveMapStrength) * offset);
        float mask = sampleMap(emissiveMaskMap, emissiveUv).x;
        float glow = saturate((fresnelGlow + mat(FresnelAddEmissive)) + values.x * spectral::softLight(tint, mask));

        float2 dissolveUv = VfxSpectralLayout.dissolve(i) + float2(mat(DissolveMaskUVOffsetX), mat(DissolveMaskUVOffsetY));
        dissolveUv = heroVfxMove(spectral::kDissolveRow, dissolveUv, mat(UVDistortionDissolveStrength) * offset);
        float dissolveMap = sampleMapWith(vfx::dissolveMap, vfxNoiseSampler, dissolveUv).x;
        float2 noise2Uv = VfxSpectralLayout.noise(i, mat(Noise2UVSelect), 3, 4, spectral::kNoise2Row);
        float noise2 = sampleMapWith(vfx::noiseMap2, vfxNoiseSampler, offset * mat(UVDistortionNoise2Strength) + noise2Uv).x;
        float2 noise1Uv = VfxSpectralLayout.noise(i, mat(Noise1UVSelect), 0, 2, spectral::kNoise1Row);
        float noise1 = sampleMapWith(vfx::noiseMap1, vfxNoiseSampler, offset * mat(UVDistortionNoise1Strength) + noise1Uv).x;
        float2 shapeOffset = offset * mat(UVDistortionShapeStrength);
        float alpha2 = sampleMapWith(vfx::alpha2Map, vfxShapeSampler, shapeOffset + VfxSpectralLayout.alpha2(i)).x;
        float shape = vfx::shapeMap.SampleBias(vfxShapeSampler, shapeOffset + VfxSpectralLayout.shape(i), scene::mipBias() - 2.0).x;

        float noise = saturate((towardOne(noise1, mat(Noise1AlphaLerpToWhite)) * towardOne(noise2, mat(Noise2AlphaLerpToWhite))) *
                               mat(AlphaNoiseMultiplier));
        float dissolve = vfx::uberDissolve(mat(AlphaDissolve) * VfxLayout.dissolveAmount(i), dissolveMap);
        float body = (saturate(((shape * alpha2) * noise) * mat(AlphaShapeNoiseMultiplier)) * dissolve) * fresnel;
        float glowAlpha = powExp2(glow, mat(EmissiveAlphaContributionSlope)) * mat(EmissiveAlphaContribution);
        float shaped = (glowAlpha + body) + (spectral::band(body) >= ditherThreshold(i.position().xy) ? 1.0 : 0.0);

        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        float alpha = vfxBlendAlpha(i, shaped, gap, viewExposure());
        float ghost = mad(sampleMap(albedo, VfxSpectralLayout.albedo(i)).w, alpha, mat(GhostPrepassAlphaBoost));
        float distance = i.fog().x;
        float hidden = 1.0 - forward::fogTransmittance(distance, VfxForwardLayout.fogDensity(i));
        return float4(forward::fogColor(distance, i.viewPosition()) * hidden, ghost);
    }
};
