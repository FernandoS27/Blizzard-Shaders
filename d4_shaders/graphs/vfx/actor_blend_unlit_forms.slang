// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The forward uber of graphs/vfx/actor_blend.slang with its colour and glow as a policy (V5
// round 3, fork L3): `vfx_actor_blend_uber_unlit_fakeReflection` masks its colour by its alpha,
// `vfx_actor_blend_uber_unlit_vertexAnim_noise_directional_skinEabled` glows by its emissive mask
// alone. Its root is roots/vfx/particle_ps.slang.

#include "prelude.slangh"

/// What an unlit form makes of the colour map's colour and of the glow.
public interface IVfxBlendUnlitForm
{
    /// The colour map's @p color before the vertex's: scaled by the colour fresnel's @p scale
    /// unless @p graded. @p shaped is the shape's alpha after the vertex fresnel.
    static float3 color(float3 color, float scale, bool graded, float shaped) { return graded ? color : scale * color; }
    /// The glow of emissive mask @p mask by the vertex's emissive fresnel @p fresnel.
    static float glow(float mask, float fresnel) { return vfxGlow(mask, fresnel); }
}

/// `_fakeReflection`: the colour masked by the shape's alpha where Fake Reflection Uses Alpha As
/// Mask is on.
public struct VfxBlendUnlitFakeReflection : IVfxBlendUnlitForm
{
    public override static float3 color(float3 color, float scale, bool graded, float shaped)
    {
        return (matOn(FakeReflectionUsesAlphaAsMask) ? shaped : 1.0) * (graded ? color : scale * color);
    }
};

/// `_noise_directional`: the emissive mask's glow, no fresnel.
public struct VfxBlendUnlitMaskGlow : IVfxBlendUnlitForm
{
    public override static float glow(float mask, float fresnel) { return mask; }
};

/// VfxActorBlendUnlit with its colour and glow from @p P.
public struct VfxActorBlendUnlitFormed<A : IVfxActor, N : IVfxNoise, D : IVfxDistortion, T : IVfxTestedForm,
                                       F : IVfxBlendFog, P : IVfxBlendUnlitForm> : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float3 values = A.values(i);
        float2 offset = D.offset<A>(i, values);
        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        VfxShape v = vfxBlendShape<N, D>(i, values, offset, vfxBlendSoftness(gap));
        float4 vertexFresnel = i.texcoord(D4_VFX_FRESNEL);
        float2 scale = T.fresnelColor(vertexFresnel);
        float2 gradient = vfxGradientClamp(float2(scale.x * v.gradient.x, v.gradient.y));
        float glow = P.glow(vfxEmissiveMask(i, values), T.fresnelEmissive(vertexFresnel));
        float unlit = saturate((v.shape * mat(AlphaShapeNoiseMultiplier)) * vfxAlphaNoise<N>(v)) * v.dissolve;
        float shaped = unlit * T.fresnelAlpha(vertexFresnel);

        float2 colorUv = D.move(vfxPair(i, D4_VFX_PAIR_color), offset, mat(UVDistortionColorStrength));
        bool graded = mat(ZSwitchActorColorMethod) == ColorMethod.Gradient;
        float3 color = P.color(sampleMapWith(vfx::colorMap, vfxNoiseSampler, graded ? gradient : colorUv).xyz, scale.y, graded, shaped);
        color = matOn(UseVertexColor) ? color * i.color0().xyz : color;
        float3 recolored = vfxRecolor<A>(color * mat(ColorGlobalTint).xyz);

        float exposure = viewExposure();
        float alpha = vfxBlendAlpha(i, shaped, gap, exposure);
        return float4(F.apply(i, vfxBlendColor(recolored, shaped, glow, exposure)), alpha);
    }
};
