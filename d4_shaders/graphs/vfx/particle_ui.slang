// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The UI particle (V5 round 2, fork E): `vfx_particle_blend_uber_unlit_UI`, drawn over the
// tone-mapped frame. The forward particle's front (graphs/vfx/particle.slang) with no recolour,
// fog or exposure; its alpha's banding broken with a noise where its colour is dark, and its
// light graded through the frame's colour table. Root: roots/vfx/particle_ps.slang.

#include "prelude.slangh"

__include "graphs/vfx/particle";

// The UV pairs are packed as the forward particle's; the quad's corner (unread) and the values
// follow them (D4_VFX_FRESNEL - 1), as on the polar particle's vertex programs.

namespace diablo4::vfx
{
/// The interleaved gradient noise's weights on the pixel and its scale. // formula
static const float2 kUiIgnWeights = float2(0.06711056, 0.00583715);
static const float kUiIgnScale = 52.9829189;
/// The banding smooth: alphas past 0.002 are lowered by UI Banding Smooth Factor in steps of
/// 0.005, dithered by a hundredth of the noise, and those past 0.999 kept whole.
static const float kUiBandFloor = 0.002;
static const float kUiBandCeiling = 0.999;
static const float kUiBandStep = 0.005;
static const float kUiBandNoise = 0.01;
/// Where the colour is this bright (its length), the alpha is left as it is.
static const float kUiBandBright = 0.8;

/// The pixel's interleaved gradient noise, 0..1.
float uiGradientNoise(float2 pixel) { return frac(frac(dot(pixel, kUiIgnWeights)) * kUiIgnScale); }

/// @p alpha with its banding broken: lowered and dithered by the noise UI Smooth Noise Type picks.
float uiBandingSmoothed(float alpha, float2 pixel)
{
    float noise = mat(UISmoothNoiseType) == UiSmoothNoise.BlueNoise ? ditherNoise(pixel) : uiGradientNoise(pixel);
    float banded = max(float(sign(alpha - kUiBandFloor)), 0.0) *
                   ((alpha - mat(UIBandingSmoothFactor) * kUiBandStep) + noise * kUiBandNoise);
    return max(float(sign(alpha - kUiBandCeiling)), 0.0) * (1.0 - banded) + banded;
}

/// @p rgb graded as DisplayMap grades the frame: in BT.2020 through the colour table.
float3 uiGraded(float3 rgb)
{
    float3 wide = mul(display::kBt709ToBt2020, rgb);
    return uiColorTable.Sample(uiColorTableSampler, grading::clutCoordinate(wide + display::kClutBlackFloor)).xyz;
}
} // namespace diablo4::vfx

/// The UI particle: the forward particle's shape, noises, dissolve and colour; its alpha faded by
/// its brightness, the vertex's and the scene's soft edge and thresholded, its banding smoothed
/// where the colour is dark; the colour by its tint and intensity under the emission, graded.
public struct VfxParticleUiForward<D : IVfxParticleDistortion, N : IVfxParticleNoise, X : IVfxParticleDissolve>
    : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        float2 offset = D.offset(i);
        float2 noise = N.sample<D>(i, offset);
        float2 shapeUv = D.move(vfxParticlePair(i, D4_VFX_PAIR_shape), offset, mat(UVDistortionShapeStrength));
        float shape = vfx::shapeMap.SampleBias(vfxShapeSampler, shapeUv, scene::mipBias() - 2.0).x;
        float alpha1 = matOn(Alpha1Inverse) ? 1.0 - shape : shape;
        portableClip(alpha1 - kShapeCutoff);

        float keep = X.keep<D>(i, offset, gap);
        float shaped = N.shaped(alpha1, noise);
        float dyeT = shaped * keep;
        float2 colorUv = mat(ZSwitchParticleColorMethod) == ColorMethod.Gradient ?
                             vfxGradientClamp(float2(X.gradientU(shaped, dyeT), 1.0 - VfxParticleLayout.values(i).z)) :
                             D.move(vfxParticlePair(i, D4_VFX_PAIR_color), offset, mat(UVDistortionShapeStrength));
        float4 color = sampleMapWith(vfx::colorMap, vfxNoiseSampler, colorUv);

        float faded = saturate(((keep * N.alphaShape(alpha1, noise)) * color.w) * mat(AlphaBrightnessGlobal)) * i.color0().w;
        float alpha = forward::thresholded(faded * forward::softFade(gap, mat(AlphaSoftDistance)));
        float3 rgb = saturate(((color.xyz * i.color0().xyz) * mat(ColorGlobalTint).xyz) * mat(ColorIntensity));
        float brightness = sqrt((rgb.y * rgb.y + rgb.x * rgb.x) + rgb.z * rgb.z);
        float smoothed = vfx::uiBandingSmoothed(alpha, i.position().xy);

        float emission = (mat(EmissiveMultiplier) * VfxParticleLayout.values(i).x) * mat(RemotePlayerAlphaFadeValue);
        float3 lit = (scene::emissionScale() * emission + VfxParticleLayout.vertexLight(i)) * rgb;
        return float4(vfx::uiGraded(lit), brightness > vfx::kUiBandBright ? alpha : smoothed);
    }
};
