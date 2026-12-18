// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The noise-additive uber's model surfaces (V5 round 3, fork G):
// `vfx_actor_transparent_uber_pbr_unlit_noiseAdditive` and its `_vertexAnim` form. V3's forward
// uber (graphs/vfx/actor_blend.slang) whose noises each take their Alpha Multiply first, and the
// shape and alpha the brighter of the two; its glow is the emissive mask's alone. Root:
// roots/vfx/particle_ps.slang.

#include "prelude.slangh"

__include "graphs/vfx/actor_blend_lit";

/// The additive noises: noise 2 by its Alpha Multiply as read (noise 1 by vfxBlendShapeAdditive),
/// the shape's and the alpha's the brighter of the two.
public struct VfxNoiseBrighter : IVfxNoise
{
    public static float second<D : IVfxDistortion>(Interpolants i, float2 offset)
    {
        return VfxNoiseTwo.second<D>(i, offset) * mat(Noise2AlphaMultiply);
    }
    public static float sample(float2 uv) { return VfxNoiseTwo.sample(uv); }
    public static float shape(float first, float second) { return saturate(max(first * mat(Noise1AlphaMultiply), second)); }
    public static float alpha(float first, float second) { return saturate(max(first, second)); }
};

/// vfxBlendShapeMasked with VfxNoiseBrighter, noise 1 kept by its Alpha Multiply as the alpha
/// takes it.
VfxShape vfxBlendShapeAdditive<D : IVfxDistortion>(Interpolants i, float3 values, float2 offset, float softness)
{
    VfxShape v = vfxBlendShapeMasked<VfxNoiseBrighter, D>(i, values, offset, softness, vfxPair(i, D4_VFX_PAIR_noise1));
    v.noise1 = v.noise1 * mat(Noise1AlphaMultiply);
    return v;
}

/// vfxBlendColor with the emission laid on the colour before the frame's emission scale.
float3 vfxNoiseAdditiveColor(float3 recolored, float shaped, float glow, float exposure)
{
    float3 albedo = vfxHostileTint(recolored);
    float3 color = matOn(ExposureCompensationEnabled) ? albedo / exposure : albedo;
    float3 sea = scene::helltideWaterColor();
    float3 water = (((sea * vfx::kWaterDarken) * shaped + sea) - color) * vfxWet() + color;
    color = matOn(RecolorForHelltideWater) ? water : color;
    float emission = (glow * mat(EmissiveMultiplier)) * mat(RemotePlayerAlphaFadeValue);
    return (color * emission) * scene::emissionScale() + color;
}

/// The noise-additive uber: values @p A, distortion @p D, and the fog @p F; the alpha by the
/// vertex fresnel (VfxFormAlphaTest's), the colour by none.
public struct VfxActorNoiseAdditiveUnlit<A : IVfxActor, D : IVfxDistortion, F : IVfxBlendFog> : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float3 values = A.values(i);
        float2 offset = D.offset<A>(i, values);
        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        VfxShape v = vfxBlendShapeAdditive<D>(i, values, offset, vfxBlendSoftness(gap));
        float2 gradient = vfxGradientClamp(v.gradient);
        float glow = vfxEmissiveMask(i, values);

        float2 colorUv = D.move(vfxPair(i, D4_VFX_PAIR_color), offset, mat(UVDistortionColorStrength));
        bool graded = mat(ZSwitchActorColorMethod) == ColorMethod.Gradient;
        float3 color = sampleMapWith(vfx::colorMap, vfxNoiseSampler, graded ? gradient : colorUv).xyz;
        color = matOn(UseVertexColor) ? color * i.color0().xyz : color;
        float3 recolored = vfxRecolor<A>(color * mat(ColorGlobalTint).xyz);

        float unlit = saturate((v.shape * mat(AlphaShapeNoiseMultiplier)) * vfxAlphaNoise<VfxNoiseBrighter>(v)) * v.dissolve;
        float shaped = unlit * VfxFormAlphaTest.fresnelAlpha(i.texcoord(D4_VFX_FRESNEL));
        float exposure = viewExposure();
        float alpha = vfxBlendAlpha(i, shaped, gap, exposure);
        return float4(F.apply(i, vfxNoiseAdditiveColor(recolored, shaped, glow, exposure)), alpha);
    }
};
