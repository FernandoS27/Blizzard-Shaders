// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The lit transparent actor surfaces fork E left (V5 round 3, fork L6), fronts on
// graphs/vfx/actor_transparent.slang's VfxActorTransparent: `actor_transparent_textureSet2_
// colorMult_uvDist2`, two texture sets multiplied on one distortion; `actor_blend_trans`, the
// PBR maps under the exposure with the blend uber's fresnel or shape alpha; and the waterfall
// (`waterfall_blend_trans_am2x_cGrad_aGrad_uvDist2x`), the blend uber's two distortions, shape,
// noises and gradient on a 4% dielectric whose roughness is its alpha.

#include "prelude.slangh"
__include "graphs/vfx/actor_transparent_folded";

/// `actor_transparent_textureSet2_colorMult_uvDist2`'s interpolants: each set's distortion map's UV
/// and its own, the first set's on TEXCOORD8 and the second's on 7; the alpha mask's on 9.
public struct VfxColorMultUvs
{
    [ForceInline] public static float4 first(Interpolants i) { return i.texcoord8(); }
    [ForceInline] public static float4 second(Interpolants i) { return i.texcoord7(); }
    [ForceInline] public static float2 mask(Interpolants i) { return i.texcoord9().xy; }
};

/// A set's UV (0..1) moved by @p offset (-1..1) in its -1..1 range.
float2 vfxLitOffsetUv(float2 uv, float2 offset) { return ((uv * 2.0 - 1.0) + offset) * 0.5 + 0.5; }

/// `actor_transparent_textureSet2_colorMult_uvDist2`: both sets moved by the product of the two
/// distortion maps (through the probes' sampler) about its middle by UV Distortion Global
/// Strength; each map read on both and multiplied: the colour map twice over the albedo, the
/// normal maps blended, the roughness, metal, emissive mask (by Emissive Multiply Contrast
/// Factor, glowing by Emissive Multiplier) and alpha (by Alpha Noise Multiplier, its second set
/// and the mask through the noise sampler).
public struct VfxLitFrontColorMult : IVfxLitFront
{
    public static VfxLitSurface surface(Interpolants i)
    {
        float4 first = VfxColorMultUvs.first(i), second = VfxColorMultUvs.second(i);
        float2 warp = sampleMapWith(vfx::distortionMap2, passSampler3, first.xy).xy * 2.0 *
                      sampleMapWith(vfx::distortionMap1, passSampler3, second.xy).xy;
        float2 offset = ((warp - 0.5) * mat(UVDistortionGlobalStrength) + 0.5) * 2.0 - 1.0;
        float2 uvA = vfxLitOffsetUv(first.zw, offset), uvB = vfxLitOffsetUv(second.zw, offset);

        float3 nA = unpackNormal(sampleMap(normal, uvA).xy), nB = unpackNormal(sampleMap(normal, uvB).xy);
        float3 n = normalize(float3(nB.xy * nA.z + nB.z * nA.xy, nB.z * nA.z));
        float glow = sampleMap(emissiveMaskMap, uvA).x * mat(EmissiveMultiplyContrastFactor) *
                     sampleMap(emissiveMaskMap, uvB).x * mat(EmissiveMultiplier);

        VfxLitSurface s;
        s.albedo = saturate(sampleMap(vfx::colorMap, uvA).rgb * 2.0 * sampleMap(albedo, uvB).rgb);
        s.normal = tangentToView(n, i);
        s.roughness = saturate(sampleMap(roughness, uvB).x * sampleMap(roughness, uvA).x);
        s.metal = saturate(sampleMap(metal, uvB).x * sampleMap(metal, uvA).x);
        s.ao = 1.0;
        s.emission = s.albedo * glow;
        s.alpha = saturate(sampleMap(vfx::alphaNoiseMap1, uvA).x * mat(AlphaNoiseMultiplier) *
                           sampleMapWith(vfx::alphaNoiseMap1, vfxNoiseSampler, uvB).x *
                           sampleMapWith(vfx::alphaShapeMap, vfxNoiseSampler, VfxColorMultUvs.mask(i)).x);
        return s;
    }
};

/// The blend ubers' brightest Color Intensity.
static const float kVfxBlendMaxIntensity = 1000.0;

/// `actor_blend_trans`'s interpolants: the metal map's (TEXCOORD7.xy) and the colour map's (zw),
/// the normal map's (8.xy) and the emissive mask's (zw), the roughness map's (9.xy).
public struct VfxBlendTransUvs
{
    [ForceInline] public static float2 metal(Interpolants i) { return i.texcoord7().xy; }
    [ForceInline] public static float2 color(Interpolants i) { return i.texcoord7().zw; }
    [ForceInline] public static float2 normal(Interpolants i) { return i.texcoord8().xy; }
    [ForceInline] public static float2 emissive(Interpolants i) { return i.texcoord8().zw; }
    [ForceInline] public static float2 roughness(Interpolants i) { return i.texcoord9().xy; }
};

/// `actor_blend_trans`: the colour map by Color Global Tint and Color Intensity, under the exposure
/// (by Exposure Compensation); the normal, roughness and metal maps; glowing by the emissive mask
/// and Emissive Multiplier. Its alpha the vertex's alpha by COLOR2's x and Alpha Brightness Global,
/// the soft edge toward hard by Alpha Soft To Hard Blend, and where Zswitch Fresnel a fresnel on the
/// vertex normal (Fresnel Power, Slope and Inverse), else the colour map's alpha to a power from
/// Alpha Dissolve Power Max toward 1 by COLOR1's w.
public struct VfxLitFrontBlendTrans : IVfxLitFront
{
    public static VfxLitSurface surface(Interpolants i)
    {
        float facing = dot(normalize(-i.viewPosition()), VfxLitSurfaceLayout.vertexNormal(i));
        float rim = saturate(saturate(powExp2(abs(facing), mat(FresnelPower))) * mat(FresnelSlope));
        float power = (1.0 - mat(AlphaDissolvePowerMax)) * i.color1().w + mat(AlphaDissolvePowerMax);
        float4 base = sampleMap(vfx::colorMap, VfxBlendTransUvs.color(i));
        float shape = saturate(powExp2(base.a, power));
        float picked = matOn(ZswitchFresnel) ? invertBy(rim, mat(FresnelInverse)) : shape;
        float soft = forward::softFade(forward::depthGap(i.viewPosition().z, i.position().xy), kVfxLitSoftDistance);
        float blend = (1.0 - soft) * mat(AlphaSoftToHardBlend) + soft;
        float exposure = viewExposure() * mat(ExposureCompensation);
        float3 color = (mat(ColorGlobalTint).rgb * base.rgb) * clamp(mat(ColorIntensity), 0.0, kVfxBlendMaxIntensity);

        VfxLitSurface s;
        s.albedo = saturate(color / exposure);
        s.normal = tangentToView(unpackNormal(sampleMap(normal, VfxBlendTransUvs.normal(i)).xy), i);
        s.roughness = saturate(sampleMap(roughness, VfxBlendTransUvs.roughness(i)).x);
        s.metal = saturate(sampleMap(metal, VfxBlendTransUvs.metal(i)).x);
        s.ao = 1.0;
        s.emission = s.albedo * (sampleMap(emissiveMaskMap, VfxBlendTransUvs.emissive(i)).x * mat(EmissiveMultiplier));
        s.alpha = (((i.color0().w * i.color2().x) * mat(AlphaBrightnessGlobal)) * blend) * picked;
        return s;
    }
};

/// The waterfall's interpolants: each distortion map's UV and its noise's (TEXCOORD8, 9), the
/// shape's and the colour mask's (10), the dissolve's (11.xy); the vertex's opacity (12.x)
/// [inferred].
public struct VfxWaterfallUvs
{
    [ForceInline] public static float4 first(Interpolants i) { return i.texcoord8(); }
    [ForceInline] public static float4 second(Interpolants i) { return i.texcoord9(); }
    [ForceInline] public static float2 shape(Interpolants i) { return i.texcoord10().xy; }
    [ForceInline] public static float2 colorMask(Interpolants i) { return i.texcoord10().zw; }
    [ForceInline] public static float2 dissolve(Interpolants i) { return i.texcoord11().xy; }
    [ForceInline] public static float opacity(Interpolants i) { return i.texcoord12().x; }
};

/// `waterfall_blend_trans_am2x_cGrad_aGrad_uvDist2x`: the two distortion maps (by UV Distortion 1
/// and 2 U and V Strength, UV Distortion Global Strength and the effect's distortion) move the
/// shape (by UV Distortion Shape Strength) and the noises; the dissolve to the shape's inverse
/// by the shape and the noises (Alpha Noise Multiplier, Alpha Shape Noise Multiplier), to a power
/// from Alpha Dissolve Power Max toward 1 by Alpha Dissolve Blend, by the opacity, Alpha
/// Brightness, the dissolve to the opacity's inverse and the soft edge (Alpha Soft Distance,
/// inverted by Invert Soft Alpha), faded out (Alpha Soft Fade Out Distance) where Use Alpha Soft
/// Fade Out Distance. The colour read along the gradient at Color Gradient V (by the effect's),
/// toward the colour mask by Color Mask Amount On Gradient V, by Color Intensity, under the
/// exposure (by Exposure Compensation); on the vertex normal; its roughness the alpha.
public struct VfxLitFrontWaterfall : IVfxLitFront
{
    public static VfxLitSurface surface(Interpolants i)
    {
        float4 first = VfxWaterfallUvs.first(i), second = VfxWaterfallUvs.second(i);
        float2 d2 = sampleMapWith(vfx::distortionMap2, passSampler3, second.xy).xy * 2.0 - 1.0;
        float2 d1 = sampleMapWith(vfx::distortionMap1, passSampler3, first.xy).xy * 2.0 - 1.0;
        float2 thrown = (mat(UVDistortionGlobalStrength) * actor::vfxValues().y) *
                        (float2(mat(UVDistortion1UStrength), mat(UVDistortion1VStrength)) * d1 +
                         float2(mat(UVDistortion2UStrength), mat(UVDistortion2VStrength)) * d2);
        float shape = sampleMapWith(vfx::shapeMap, passSampler3, thrown * mat(UVDistortionShapeStrength) +
                                    VfxWaterfallUvs.shape(i)).x;
        float dissolve = sampleMap(vfx::dissolveMap, VfxWaterfallUvs.dissolve(i)).x;
        float eaten = saturate(powExp2(dissolve, 1.0 - shape));
        float noise2 = sampleMapWith(vfx::noiseMap2, passSampler3, thrown + second.zw).x;
        float noise = saturate((noise2 * mat(AlphaNoiseMultiplier)) *
                               sampleMapWith(vfx::noiseMap1, passSampler3, thrown + first.zw).x);
        float shaped = saturate(((eaten * shape) * noise) * mat(AlphaShapeNoiseMultiplier));
        float power = (1.0 - mat(AlphaDissolvePowerMax)) * mat(AlphaDissolveBlend) + mat(AlphaDissolvePowerMax);
        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        float soft = forward::softFade(gap, mat(AlphaSoftDistance));
        float opacity = VfxWaterfallUvs.opacity(i);
        float alpha = (((saturate(powExp2(shaped, power)) * opacity) * mat(AlphaBrightness)) *
                       powExp2(dissolve, 1.0 - opacity)) * (matOn(InvertSoftAlpha) ? 1.0 - soft : soft);
        float fadeOut = forward::softFade(gap, mat(AlphaSoftFadeOutDistance));
        alpha = matOn(UseAlphaSoftFadeOutDistance) ? (1.0 - fadeOut) * alpha : alpha;
        float gradientV = 1.0 - mat(ColorGradientV) * actor::vfxValues().z;
        float masked = (sampleMap(vfx::colorMaskMap, VfxWaterfallUvs.colorMask(i)).x - gradientV) *
                       mat(ColorMaskAmountOnGradientV) + gradientV;
        float3 color = sampleMapWith(vfx::colorMap, vfxNoiseSampler, float2(0.0, masked)).rgb *
                       clamp(mat(ColorIntensity), 0.0, kVfxBlendMaxIntensity);

        VfxLitSurface s;
        s.albedo = saturate(color / (viewExposure() * mat(ExposureCompensation)));
        s.normal = VfxLitSurfaceLayout.vertexNormal(i);
        s.roughness = saturate(alpha);
        s.metal = 0.0;
        s.ao = 1.0;
        s.emission = 0.0;
        s.alpha = alpha;
        return s;
    }
};
