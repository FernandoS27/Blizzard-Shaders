// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The VFX layer heroes, mounts, items and armour hair lay over their surface.

#include "prelude.slangh"

/// A layer map's UV by its type (LayerUv): the second set, around the bounds, else the first.
float2 heroVfxUv(float type, float4 uv0, float4 obj)
{
    return type == LayerUv.Second ? uv0.zw
         : type == LayerUv.BoundsCylinder ? actor::boundsCylinderUv(obj)
         : uv0.xy;
}

/// A UV through CBMatTex row @p row's transform, the distortion's offset added to its
/// translation.
float2 heroVfxMove(uint row, float2 uv, float2 offset)
{
    return float2((gMatTex[row].w + offset.x) + mad(gMatTex[row].y, uv.y, gMatTex[row].x * uv.x),
                  (gMatTex[row + 1].w + offset.y) + mad(gMatTex[row + 1].y, uv.y, gMatTex[row + 1].x * uv.x));
}

/// The layer laid over a surface: a distortion, two noises through a colour gradient or map,
/// masked by a shape. The shape and the gradient read through the druid dissolve's sampler,
/// the rest through the noise's.
public struct HeroVfxLayerNode
{
    public float2 offset, uvGlobal;
    public float noise1, noise2, mask, colorWeight, emWeight, emNoise;
    public float3 color;

    public static HeroVfxLayerNode make(float4 uv0, float4 obj)
    {
        HeroVfxLayerNode o;
        float2 distortXy = toSigned(sampleMapWith(actor::distortionMap, uvNoiseSampler,
                                        matTexTransform(D4_MATTEX_VFX_DISTORTION,
                                                          heroVfxUv(mat(ChrGlobalUVType), uv0, obj))).xy);
        o.offset = float2((mat(UVDistortion1UStrength) * distortXy.x) * mat(UVDistortionGlobalStrength),
                          (mat(UVDistortion1VStrength) * distortXy.y) * mat(UVDistortionGlobalStrength));
        float2 uvNoise = heroVfxUv(mat(ChrNoiseUVType), uv0, obj);
        o.noise2 = sampleMapWith(actor::vfxNoise2Map, uvNoiseSampler,
                                heroVfxMove(D4_MATTEX_VFX_NOISE2, uvNoise, mat(UVDistortionNoise2Strength) * o.offset)).x;
        o.noise1 = sampleMapWith(actor::vfxNoise1Map, uvNoiseSampler,
                                heroVfxMove(D4_MATTEX_VFX_NOISE1, uvNoise, mat(UVDistortionNoise1Strength) * o.offset)).x;
        float2 uvShape = heroVfxUv(mat(ChrShapeMaskUVType), uv0, obj) + mat(UVDistortionShapeStrength) * o.offset;
        float shape = actor::vfxShapeMap.SampleBias(dissolveSampler, matTexTransform(D4_MATTEX_VFX_SHAPE, uvShape), scene::mipBias() - 2.0).x +
                      mat(MaskAdd);
        float mask = saturate((shape / ((1.0 / mat(MaskBias) - 2.0) * (1.0 - shape) + 1.0)) * mat(MaskStrength));
        o.mask = mask;
        float gradientU = saturate(mat(ColorGradientUScalar) *
                                   (saturate((max(mat(Noise1ColorGradientMultiply) * o.noise1, o.noise2 * mat(Noise2ColorGradientMultiply)) - 0.5) *
                                                 (mat(ColorAlphaContrast) + 1.0) +
                                             0.5) +
                                    mat(ColorGradientUAdd)));
        o.uvGlobal = heroVfxUv(mat(ChrGlobalUVType), uv0, obj);
        float3 layerMap = sampleMapWith(actor::vfxLayerMap, uvNoiseSampler,
                                       heroVfxMove(D4_MATTEX_VFX_COLOR, o.uvGlobal, mat(UVDistortionColorStrength) * o.offset)).xyz;
        float3 layerGradient = sampleMapWith(actor::vfxLayerMap, dissolveSampler, float2(gradientU, mat(ColorGradientV))).xyz;
        o.color = mat(ChrColorMethod) == ColorMethod.Gradient ? layerGradient : layerMap;
        float colorLerp = mat(ChrVfxLayerColorLerp);
        o.colorWeight = ((mask - (colorLerp * 2.0) * mask) + (1.0 - mask) * mad(colorLerp, 2.0, -1.0)) * colorLerp +
                        (colorLerp * 2.0) * mask;

        // The emission's weight and noise.
        float emLerp = mat(ChrVfxLayerEmissiveLerp);
        o.emWeight = emLerp * (((mask - (mask * 2.0) * emLerp) + mad(emLerp, 2.0, -1.0) * (1.0 - mask)) + mask * 2.0);
        o.emNoise = saturate((max(mat(Noise1EmissiveMultiply) * o.noise1, mat(Noise2EmissiveMultiply) * o.noise2) - 0.5) *
                                 (mat(EmissiveAlphaContrast) + 1.0) +
                             0.5);
        return o;
    }

    /// The emissive map (202) at the distorted UV.
    public float emissiveMap()
    {
        return sampleMap(actor::emissive2Map, heroVfxMove(D4_MATTEX_VFX_EMISSIVE, uvGlobal, mat(UVDistortionEmissiveStrength) * offset)).x;
    }
};
