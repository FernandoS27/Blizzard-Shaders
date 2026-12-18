// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The old fresnel actors (V5 round 3, fork H): `actor_add_trans`, `actor_blend_trans_cGrad`,
// `_am_cGrad`, `actor_transparent_fresnel_am2x_cGrad_*`, `actor_fireball_sphereExplosion` and the
// witch's fireball. A model surface the effect lays over the scene, faded by a fresnel of the view
// on its normal and softened where it meets the scene; their colour is read along a gradient (89)
// by their alpha, or from a map. Each was built by hand, so each keeps its own operation order.
// Root: roots/vfx/particle_ps.slang.

#include "prelude.slangh"

__include "graphs/vfx/actor_blend";
__include "graphs/vfx/particle_legacy";

/// Where the old fresnel actors' vertex programs leave what they pass: the UV pairs two to a
/// TEXCOORD from 7, the vertex colour's alpha (COLOR0.w) where the fade rides COLOR1.
public struct VfxFresnelActorLayout
{
    [ForceInline] public static float2 pair(Interpolants i, int k) { return vfxPackedPair(i, 7, k); }
    [ForceInline] public static float vertexAlpha(Interpolants i) { return i.color0().w; }
};

/// The depth gap the supersoft form's soft edge fades in over.
static const float kSupersoftDistance = 7.0;
/// The most Color Intensity brightens the two-sided form.
static const float kTwoSidedIntensityMax = 100.0;

/// How squarely the view meets the surface: |N . V|.
float vfxFresnelFacing(Interpolants i) { return abs(dot(normalize(-i.viewPosition()), i.viewNormal())); }

/// The fresnel: the facing raised to Fresnel Power, saturated.
float vfxFresnelRaised(Interpolants i) { return saturate(powExp2(vfxFresnelFacing(i), mat(FresnelPower))); }

/// ... by Fresnel Slope, saturated again.
float vfxFresnelSloped(Interpolants i) { return saturate(vfxFresnelRaised(i) * mat(FresnelSlope)); }

/// A distortion map (`105` or `106`) at @p uv through @p mapSampler, -1..1.
float2 vfxFresnelWarp(Texture2D<float4> map, SamplerState mapSampler, float2 uv)
{
    return toSigned(sampleMapWith(map, mapSampler, uv).xy);
}

/// The two distortions' offset (pairs 0 and 1), by their U and V strengths and UV Distortion
/// Global Strength.
float2 vfxFresnelOffset2(Interpolants i, SamplerState mapSampler)
{
    float2 warp2 = vfxFresnelWarp(vfx::distortionMap2, mapSampler, VfxFresnelActorLayout.pair(i, 1));
    float2 warp1 = vfxFresnelWarp(vfx::distortionMap1, mapSampler, VfxFresnelActorLayout.pair(i, 0));
    float u = mat(UVDistortion1UStrength) * warp1.x + mat(UVDistortion2UStrength) * warp2.x;
    float v = mat(UVDistortion1VStrength) * warp1.y + mat(UVDistortion2VStrength) * warp2.y;
    return float2(u, v) * mat(UVDistortionGlobalStrength);
}

/// The alpha shape (`108`) at @p uv, two mips sharper, through @p mapSampler.
float vfxFresnelShape(SamplerState mapSampler, float2 uv)
{
    return vfx::alphaShapeMap.SampleBias(mapSampler, uv, scene::mipBias() - 2.0).x;
}

/// The two alpha noises: the second (`14`, at @p maskUv) by Alpha Noise Multiplier, by the first
/// (`12`, at @p noiseUv), saturated.
float vfxFresnelNoise(SamplerState mapSampler, float2 maskUv, float2 noiseUv)
{
    float mask = sampleMapWith(vfx::alphaNoiseMap2, mapSampler, maskUv).x;
    float noise = sampleMapWith(vfx::alphaNoiseMap1, mapSampler, noiseUv).x;
    return saturate((mask * mat(AlphaNoiseMultiplier)) * noise);
}

/// The colour gradient (`89`) at U @p u, along V's complement of Color Gradient V.
float3 vfxFresnelGradient(SamplerState gradient, float u)
{
    return sampleMapWith(vfx::gradientMap, gradient, float2(u, 1.0 - mat(ColorGradientV))).xyz;
}

/// The gradient's U from the alpha @p alpha and the shape under the noise @p shaped over the
/// noise @p noise: toward the noise by Color Gradient Alpha Influence, toward the alpha by Color
/// Dissolve Influence.
float vfxFresnelGradientU(float alpha, float shaped, float noise)
{
    float under = mat(ColorGradientAlphaInfluence) * (noise - shaped) + shaped;
    return (alpha - under) * mat(ColorDissolveInfluence) + under;
}

/// The fresnel @p f turned toward its complement by Fresnel Inverse (`_add_trans`, `_cGrad`).
float vfxFresnelInverted(float f) { return mat(FresnelInverse) * (f * -2.0 + 1.0) + f; }

/// The fresnel's complement turned toward @p f by Fresnel Inverse (the `_am` forms).
float vfxFresnelTowardFacing(float f)
{
    float away = 1.0 - f;
    return mat(FresnelInverse) * (f - away) + away;
}

/// The soft edge against the scene over @p distance of depth gap, toward 1 by Alpha Soft To Hard
/// Blend.
float vfxFresnelHardened(Interpolants i, float distance)
{
    float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
    return vfxLegacyHardened(forward::softFade(gap, distance));
}

/// Color Intensity, at least @p floor and at most kLegacyGlowMax.
float vfxFresnelIntensity(float floor) { return min(max(mat(ColorIntensity), floor), kLegacyGlowMax); }

/// @p color tinted and brightened by Color Intensity (from @p floor), over the view's exposure by
/// Exposure Compensation.
float3 vfxFresnelExposed(float3 color, float floor)
{
    return ((mat(ColorGlobalTint).xyz * color) * vfxFresnelIntensity(floor)) / (viewExposure() * mat(ExposureCompensation));
}

/// `actor_add_trans`: the albedo (pair 0), its alpha raised to a power the vertex's alpha takes
/// from Alpha Dissolve Power Max to 1, by the inverted fresnel where Zswitch Fresnel is on; the
/// draw's fade and a hardened soft edge.
public struct VfxActorAddTrans : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float fresnel = vfxFresnelSloped(i);
        float power = towardOne(mat(AlphaDissolvePowerMax), VfxFresnelActorLayout.vertexAlpha(i));
        float4 color = sampleMap(albedo, VfxFresnelActorLayout.pair(i, 0));
        float inverted = vfxFresnelInverted(fresnel);
        float shaped = powExp2(color.w, power);
        float alpha = matOn(ZswitchFresnel) ? shaped * inverted : shaped;
        float hardened = vfxFresnelHardened(i, kLegacySoftDistance);
        float3 rgb = vfxFresnelExposed(color.xyz, 0.0);
        return float4(rgb, ((mat(AlphaBrightnessGlobal) * i.fade()) * alpha) * hardened);
    }
};

/// `actor_blend_trans_cGrad`: the shape (`12`) moved by both distortions by UV Distortion Shape
/// Strength, raised to the vertex alpha's power, by the inverted sloped fresnel where Zswitch
/// Fresnel is on; the colour along the gradient by the shape. A hardened soft edge, the fog.
public struct VfxActorBlendTrans : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float2 offset = vfxFresnelOffset2(i, d4Sampler0);
        float fresnel = vfxFresnelSloped(i);
        float power = towardOne(mat(AlphaDissolvePowerMax), VfxFresnelActorLayout.vertexAlpha(i));
        float2 shapeUv = offset * mat(UVDistortionShapeStrength) + VfxFresnelActorLayout.pair(i, 2);
        float shape = vfx::shapeMap.SampleBias(d4Sampler0, shapeUv, scene::mipBias() - 2.0).x;
        float shaped = saturate(powExp2(shape, power));
        float alpha = matOn(ZswitchFresnel) ? shaped * vfxFresnelInverted(fresnel) : shaped;
        float3 color = vfxFresnelExposed(vfxFresnelGradient(gradientSampler, shape), 0.0);
        float hardened = vfxFresnelHardened(i, kLegacySoftDistance);
        return float4(VfxBlendFogPlain.apply(i, color), (hardened * mat(AlphaBrightnessGlobal)) * alpha);
    }
};

/// The `_am` forms' shape: the alpha shape moved by the distortions' @p offset by UV Distortion
/// Shape Strength (pair 3), by Alpha Shape-Noise Multiplier, under the noises moved by UV
/// Distortion Noise Strength (2; the mask at 4), all saturated. x the noise, y the shaped.
float2 vfxFresnelAmShaped(Interpolants i, float2 offset)
{
    float noise = vfxFresnelNoise(d4Sampler0, VfxFresnelActorLayout.pair(i, 4),
                                  offset * mat(UVDistortionNoiseStrength) + VfxFresnelActorLayout.pair(i, 2));
    float shape = vfxFresnelShape(d4Sampler0, offset * mat(UVDistortionShapeStrength) + VfxFresnelActorLayout.pair(i, 3));
    return float2(noise, saturate((shape * mat(AlphaShapeNoiseMultiplier)) * noise));
}

/// `actor_blend_trans_am_cGrad`: the shape under the noises by the sloped fresnel turned by
/// Fresnel Inverse and by Alpha Brightness; the colour along the gradient between the noise, the
/// shape and that. The draw's fade and a hardened soft edge.
public struct VfxActorBlendTransAm : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float2 offset = vfxFresnelOffset2(i, d4Sampler0);
        float fresnel = vfxFresnelSloped(i);
        float2 v = vfxFresnelAmShaped(i, offset);
        float alpha = saturate((vfxFresnelTowardFacing(fresnel) * v.y) * mat(AlphaBrightness));
        float3 color = vfxFresnelGradient(gradientSampler, vfxFresnelGradientU(alpha, v.y, v.x));
        float hardened = vfxFresnelHardened(i, kLegacySoftDistance);
        return float4(vfxFresnelExposed(color, 1.0), ((alpha * i.fade()) * hardened) * mat(AlphaBrightnessGlobal));
    }
};

/// `actor_fireball_sphereExplosion`: as `_am_cGrad`, the shaped raised to Alpha Power less Alpha
/// Dissolve; Alpha Brightness on the alpha alone.
public struct VfxActorFireball : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float2 offset = vfxFresnelOffset2(i, d4Sampler0);
        float fresnel = vfxFresnelSloped(i);
        float noise = vfxFresnelNoise(d4Sampler0, VfxFresnelActorLayout.pair(i, 4),
                                      offset * mat(UVDistortionNoiseStrength) + VfxFresnelActorLayout.pair(i, 2));
        float shape = vfxFresnelShape(d4Sampler0, offset * mat(UVDistortionShapeStrength) + VfxFresnelActorLayout.pair(i, 3));
        float dissolved = saturate(powExp2((shape * mat(AlphaShapeNoiseMultiplier)) * noise, mat(AlphaPower)) - mat(AlphaDissolve));
        float faced = vfxFresnelTowardFacing(fresnel) * dissolved;
        float alpha = saturate(faced);
        float3 color = vfxFresnelGradient(gradientSampler, vfxFresnelGradientU(alpha, faced, noise));
        float hardened = vfxFresnelHardened(i, kLegacySoftDistance);
        float a = (((alpha * i.fade()) * mat(AlphaBrightness)) * hardened) * mat(AlphaBrightnessGlobal);
        return float4(vfxFresnelExposed(color, 1.0), saturate(a));
    }
};

/// The witch's fireball (`witch_fireball_proj_sphere_deletewhenyoucan`): as `_am_cGrad`, the
/// gradient read by the alpha before Alpha Brightness; the fog. Its shape reads through its own
/// sampler.
public struct VfxWitchFireball : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float2 offset = vfxFresnelOffset2(i, d4Sampler0);
        float fresnel = vfxFresnelSloped(i);
        float noise = vfxFresnelNoise(d4Sampler0, VfxFresnelActorLayout.pair(i, 4),
                                      offset * mat(UVDistortionNoiseStrength) + VfxFresnelActorLayout.pair(i, 2));
        float shape = vfxFresnelShape(vfxShapeSampler, offset * mat(UVDistortionShapeStrength) + VfxFresnelActorLayout.pair(i, 3));
        float shaped = saturate((shape * mat(AlphaShapeNoiseMultiplier)) * noise);
        float faced = vfxFresnelTowardFacing(fresnel) * shaped;
        float3 color = vfxFresnelGradient(gradientSampler, vfxFresnelGradientU(faced, shaped, noise));
        float hardened = vfxFresnelHardened(i, kLegacySoftDistance);
        float alpha = ((saturate(mat(AlphaBrightness) * faced) * i.fade()) * hardened) * mat(AlphaBrightnessGlobal);
        return float4(VfxBlendFogPlain.apply(i, vfxFresnelExposed(color, 1.0)), alpha);
    }
};

/// `_uvDist1_supersoft`: one distortion (pair 0) by UV Distortion Global Strength; the noise at
/// pair 1 moved by it, its mask at pair 3, the shape at pair 2 by UV Distortion Shape Strength;
/// the noise by the shape, by Alpha Shape-Noise Multiplier, by the turned sloped fresnel and
/// Alpha Brightness. A soft edge over a gap of kSupersoftDistance.
public struct VfxActorFresnelSupersoft : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float2 warp = vfxFresnelWarp(vfx::distortionMap1, d4Sampler0, VfxFresnelActorLayout.pair(i, 0));
        float2 offset = float2(mat(UVDistortion1UStrength) * warp.x, warp.y * mat(UVDistortion1VStrength)) *
                        mat(UVDistortionGlobalStrength);
        float fresnel = vfxFresnelSloped(i);
        float noise = vfxFresnelNoise(d4Sampler0, VfxFresnelActorLayout.pair(i, 3), offset + VfxFresnelActorLayout.pair(i, 1));
        float shape = vfxFresnelShape(d4Sampler0, offset * mat(UVDistortionShapeStrength) + VfxFresnelActorLayout.pair(i, 2));
        float shaped = (noise * shape) * mat(AlphaShapeNoiseMultiplier);
        float alpha = saturate((shaped * vfxFresnelTowardFacing(fresnel)) * mat(AlphaBrightness));
        float3 color = vfxFresnelGradient(gradientSampler, vfxFresnelGradientU(alpha, shaped, noise));
        float hardened = vfxFresnelHardened(i, kSupersoftDistance);
        return float4(vfxFresnelExposed(color, 1.0), (hardened * alpha) * mat(AlphaBrightnessGlobal));
    }
};

/// One distortion's offset (pair 0) by its U and V strengths, no global strength.
float2 vfxFresnelOffset1(Interpolants i, SamplerState mapSampler)
{
    float2 warp = vfxFresnelWarp(vfx::distortionMap1, mapSampler, VfxFresnelActorLayout.pair(i, 0));
    return float2(mat(UVDistortion1UStrength) * warp.x, warp.y * mat(UVDistortion1VStrength));
}

/// `_uvDist1_shapeMask`: the noise (pair 1) and its mask (pair 3) both moved by the distortion
/// by UV Distortion Noise Strength, the shape (pair 2) by UV Distortion Shape Strength; their
/// product raised to the vertex alpha's power, by the turned fresnel and the draw's fade; the
/// colour along the gradient by the product. A hardened soft edge, the fog.
public struct VfxActorFresnelShapeMask : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float2 offset = vfxFresnelOffset1(i, d4Sampler0);
        float2 moved = offset * mat(UVDistortionNoiseStrength);
        float noise = vfxFresnelNoise(d4Sampler0, moved + VfxFresnelActorLayout.pair(i, 3), moved + VfxFresnelActorLayout.pair(i, 1));
        float shape = vfxFresnelShape(d4Sampler0, offset * mat(UVDistortionShapeStrength) + VfxFresnelActorLayout.pair(i, 2));
        float fresnel = vfxFresnelRaised(i);
        float power = towardOne(mat(AlphaDissolvePowerMax), VfxFresnelActorLayout.vertexAlpha(i));
        float shaped = noise * shape;
        float powered = saturate(powExp2(shaped, power));
        float3 color = vfxFresnelExposed(vfxFresnelGradient(gradientSampler, shaped), 0.0);
        float hardened = vfxFresnelHardened(i, kLegacySoftDistance);
        float alpha = (((vfxFresnelTowardFacing(fresnel) * i.fade()) * powered) * mat(AlphaBrightnessGlobal)) * hardened;
        return float4(VfxBlendFogPlain.apply(i, color), alpha);
    }
};

/// `actor_transparent_oneSided_..._shapeMask`: the noise (pair 1) moved by the distortion by UV
/// Distortion Noise Strength, its mask unmoved (pair 3); the shape (pair 2) under the noise by
/// Alpha Shape-Noise Multiplier, raised to the vertex alpha's power, by the turned fresnel. No soft
/// edge; the fog. The shape and the gradient share a sampler.
public struct VfxActorFresnelOneSided : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float2 offset = vfxFresnelOffset1(i, d4Sampler0);
        float noise = vfxFresnelNoise(d4Sampler0, VfxFresnelActorLayout.pair(i, 3),
                                      offset * mat(UVDistortionNoiseStrength) + VfxFresnelActorLayout.pair(i, 1));
        float shape = vfxFresnelShape(gradientSampler, offset * mat(UVDistortionShapeStrength) + VfxFresnelActorLayout.pair(i, 2));
        float fresnel = vfxFresnelRaised(i);
        float shaped = (mat(AlphaShapeNoiseMultiplier) * noise) * shape;
        float power = towardOne(mat(AlphaDissolvePowerMax), VfxFresnelActorLayout.vertexAlpha(i));
        float powered = saturate(powExp2(shaped, power));
        float3 color = vfxFresnelExposed(vfxFresnelGradient(gradientSampler, shaped), 1.0);
        float alpha = (powered * vfxFresnelTowardFacing(fresnel)) * mat(AlphaBrightnessGlobal);
        return float4(VfxBlendFogPlain.apply(i, color), alpha);
    }
};

/// `_uvDist2_2side`: both distortions, the second's U and V strengths each on the other's lane;
/// the noise (pair 2) and its mask (pair 4) moved by it, the shape (pair 3, read plainly) by UV
/// Distortion Shape Strength; their product raised to Alpha Dissolve Power Max, by the turned
/// fresnel; the colour along the gradient by the product, Color Intensity at most
/// kTwoSidedIntensityMax. A hardened soft edge, the fog. The noise and the gradient share a sampler.
public struct VfxActorFresnelTwoSided : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float2 warp2 = vfxFresnelWarp(vfx::distortionMap2, d4Sampler0, VfxFresnelActorLayout.pair(i, 1));
        float2 warp1 = vfxFresnelWarp(vfx::distortionMap1, d4Sampler0, VfxFresnelActorLayout.pair(i, 0));
        float2 offset = float2(mat(UVDistortion1UStrength) * warp1.x + mat(UVDistortion2VStrength) * warp2.y,
                               mat(UVDistortion1VStrength) * warp1.y + mat(UVDistortion2UStrength) * warp2.x) *
                        mat(UVDistortionGlobalStrength);
        float noise = vfxFresnelNoise(d4Sampler0, offset + VfxFresnelActorLayout.pair(i, 4), offset + VfxFresnelActorLayout.pair(i, 2));
        float shape = sampleMapWith(vfx::alphaShapeMap, vfxShapeSampler,
                                    mat(UVDistortionShapeStrength) * offset + VfxFresnelActorLayout.pair(i, 3)).x;
        float fresnel = vfxFresnelRaised(i);
        float shaped = shape * noise;
        float powered = saturate(powExp2(shaped, mat(AlphaDissolvePowerMax)));
        float hardened = vfxFresnelHardened(i, kLegacySoftDistance);
        float3 gradient = vfxFresnelGradient(d4Sampler0, shaped);
        float alpha = ((powered * vfxFresnelTowardFacing(fresnel)) * hardened) * mat(AlphaBrightnessGlobal);
        float intensity = min(max(mat(ColorIntensity), 1.0), kTwoSidedIntensityMax);
        float3 color = ((mat(ColorGlobalTint).xyz * gradient) * intensity) / (viewExposure() * mat(ExposureCompensation));
        return float4(VfxBlendFogPlain.apply(i, color), alpha);
    }
};

/// `sean_test`: Color, fogged; its alpha the facing raised to edge blend, by the soft edge over
/// one unit of the depth gap and Color's w.
public struct VfxSeanTest : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float soft = saturate(forward::depthGap(i.viewPosition().z, i.position().xy));
        float alpha = (powExp2(vfxFresnelFacing(i), mat(EdgeBlend)) * soft) * mat(Color).w;
        return float4(VfxBlendFogPlain.apply(i, mat(Color).xyz), alpha);
    }
};
