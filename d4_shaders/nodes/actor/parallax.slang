// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The parallax iridescence the heroes' and items' parallax graphs lay over their surface.

#include "prelude.slangh"

/// The lean of the bent normal, the bump's bias, the mask's first step, the gradient's
/// power and the second emission's power at most.
public static const float kParallaxLean = 3.0;
public static const float kParallaxBumpBias = 0.25;
public static const float kParallaxMaskQuarter = 0.25;
public static const float kParallaxGradientPower = 0.25;
public static const float kParallaxEmissivePowerMax = 0.02;
/// The crystals': the parallax's depth (the bump's and the third emission's), and the
/// quantize's floor.
public static const float kCrystalParallaxDepth = 0.05;
public static const float kCrystalQuantizeMin = 0.01;

namespace diablo4::actor
{
/// The parallax iridescence over @p overlaid, given the view, the final normal
/// (unnormalised and normalised) and the UVs of the distortion, the two alpha noises
/// and the mask.
public void parallaxIridescence(inout Surface s, float3 overlaid, float3 viewDir, float3 nvf, float3 nfin,
                                  float2 distortionUv, float2 noise1Uv, float2 noise2Uv, float2 maskUv, Interpolants i)
{
    float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal(), vd = -viewPos;
    float4 tangent = i.viewTangent(), objectPos = ObjectLayout.objectPos(i);
    float2 uv0 = actor::PixelLayout.uv0(i).xy;
    float gDotV = dot(viewDir, normalize(geomNormal));

    // The UV distortion: a map scrolled by the actor's clock, plus the normal's lean.
    float2 distortXy = toSigned(sampleMapWith(actor::distortionMap, uvNoiseSampler, distortionUv).xy);
    float2 lean = float2(((mat(UVDistortion1UStrength) * distortXy.x) * mat(UVDistortionGlobalStrength)) * uvClock() +
                             nvf.x * kParallaxLean,
                         ((mat(UVDistortion1VStrength) * distortXy.y) * mat(UVDistortionGlobalStrength)) * uvClock() +
                             nvf.y * kParallaxLean);
    // The view in tangent space, for the bump offsets.
    float3 tanView = tangentView(vd, geomNormal, tangent);
    float invViewLen = rsqrt(dot(tanView, tanView));
    float facing = (exp2(log2(1.0 - gDotV)) - 1.0) * mat(BumpOffsetFresnelContribution) + 1.0;
    float bump = mat(BumpHeight) - 0.5;
    float offset2 = bump * (mat(Noise2BumpOffset) * facing), offset1 = bump * (mat(Noise1BumpOffset) * facing);
    float2 uvNoise2 = float2((mat(UVDistortionNoise2Strength) * lean.x + noise2Uv.x) + (offset2 * tanView.x) *
                             invViewLen,
                             (mat(UVDistortionNoise2Strength) * lean.y + noise2Uv.y) - (offset2 * tanView.y) *
                                 invViewLen);
    float2 uvNoise1 = float2((mat(UVDistortionNoise1Strength) * lean.x + noise1Uv.x) + (offset1 * tanView.x) *
                             invViewLen,
                             (mat(UVDistortionNoise1Strength) * lean.y + noise1Uv.y) - (offset1 * tanView.y) *
                                 invViewLen);
    float alphaNoise =
        saturate((sampleMapWith(actor::alphaNoise2Map, uvNoiseSampler, uvNoise2).x * mat(AlphaNoiseMultiplier)) *
                                sampleMapWith(actor::alphaNoise1Map, uvNoiseSampler, uvNoise1).x);

    // The pattern, read twice along the view by the leant normal's fresnel.
    bool cylinder = mat(CustomGradientIridescentUVType) == MapUv.BoundsCylinder;
    float2 uvPattern = cylinder ? heroCylinderUv(objectPos.xyz) : uv0;
    float2 uvBump = matTexTransform(D4_MATTEX_BUMP, uvPattern);
    float3 leant = (geomNormal - nvf) * mat(FresnelVertexNormalInfluence) + nvf;
    float leanFresnel = powExp2(1.0 - dot(viewDir, normalize(leant)), mat(IridescentFresnelPower));
    float offsetA = leanFresnel * (mat(BumpHeight) - kParallaxBumpBias), offsetB = leanFresnel * bump;
    float bumpA = sampleMap(actor::parallaxBumpMap,
                            float2((uvBump.x + kParallaxBumpBias) + (offsetA * tanView.x) * invViewLen,
                                          (uvBump.y + kParallaxBumpBias) - (offsetA * tanView.y) * invViewLen)).x;
    float bumpB = sampleMap(actor::parallaxBumpMap, float2((offsetB * tanView.x) * invViewLen + uvBump.x,
                                          uvBump.y - (offsetB * tanView.y) * invViewLen)).x;

    float mask = sampleMap(actor::parallaxMaskMap, maskUv).x;
    float pastQuarter = mask < kParallaxMaskQuarter ? 0.0 : 1.0, pastHalf = mask < 0.5 ? 0.0 : 1.0;
    float peakYz = overlaid.y < overlaid.z ? overlaid.z : overlaid.y;
    float peak = exp2(log2(overlaid.x < peakYz ? peakYz : overlaid.x));
    float layer = max((mask < 0.5 ? 0.0 : 0.5) * alphaNoise, peak * pastQuarter + (bumpB + bumpA) * 2.0) * pastHalf;

    // The gradient: a ramp read by the final normal's fresnel and a noise.
    float noise = sampleMap(actor::gradientNoiseMap, matTexTransform(D4_MATTEX_GRADIENT_NOISE, uvPattern)).x *
                  mat(GradientNoiseStrength);
    float shift = mat(GradientShiftStrength) * (powExp2(1.0 - dot(viewDir, nfin), mat(IridescentFresnelPower)) + noise);
    float2 uvGradient = cylinder ? boundsCylinderUv(objectPos) : uv0;
    float grad = sampleMap(actor::gradientMap, matTexTransform(D4_MATTEX_GRADIENT, uvGradient)).x * pastQuarter;
    float3 ramp = sampleMap(actor::colorRampMap, float2(shift, shift)).xyz * pastQuarter;
    float rampYz = ramp.y < ramp.z ? ramp.z : ramp.y;
    float weight = powExp2(grad, kParallaxGradientPower) * (ramp.x < rampYz ? rampYz : ramp.x);
    float tint = mat(Emissive2ColorMultiplier) * layer;
    s.albedo = overlaid * (tint + (1.0 - mask)) + weight * (ramp - tint * overlaid);
    s.emission = s.emission +
                 powExp2(mat(Emissive2Multiplier) * layer, min(mat(Emissive2Power), kParallaxEmissivePowerMax));
}
} // namespace diablo4::actor
