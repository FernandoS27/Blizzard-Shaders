// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The forward uber of graphs/vfx/actor_blend.slang with its recolour as a policy (V5 round 3,
// fork B): `Inarius_Tendril_Glow_...` has no hue shift. Its root is roots/vfx/particle_ps.slang.

#include "prelude.slangh"

/// How a form recolours the colour for the values of @p A.
public interface IVfxRecolor
{
    static float3 recolor<A : IVfxActor>(float3 color);
}

/// vfxRecolor: the hue shift, then the grade, the dye and the damage ramp.
public struct VfxRecolorHue : IVfxRecolor
{
    public static float3 recolor<A : IVfxActor>(float3 color) { return vfxRecolor<A>(color); }
};

/// Without HSV Hue Shift: the grade, the dye and the damage ramp.
public struct VfxRecolorNoHue : IVfxRecolor
{
    public static float3 recolor<A : IVfxActor>(float3 color) { return vfx::damageRemap(A.dye(vfx::grade(color))); }
};

/// VfxActorBlendUnlit, recoloured by @p R.
public struct VfxActorBlendUnlitRecolored<A : IVfxActor, N : IVfxNoise, D : IVfxDistortion, T : IVfxTestedForm,
                                          F : IVfxBlendFog, R : IVfxRecolor> : IVfxForwardGraph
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
        float glow = vfxGlow(vfxEmissiveMask(i, values), T.fresnelEmissive(vertexFresnel));

        float2 colorUv = D.move(vfxPair(i, D4_VFX_PAIR_color), offset, mat(UVDistortionColorStrength));
        bool graded = mat(ZSwitchActorColorMethod) == ColorMethod.Gradient;
        float3 color = sampleMapWith(vfx::colorMap, vfxNoiseSampler, graded ? gradient : colorUv).xyz;
        color = graded ? color : scale.y * color;
        color = matOn(UseVertexColor) ? color * i.color0().xyz : color;
        float3 recolored = R.recolor<A>(color * mat(ColorGlobalTint).xyz);

        float unlit = saturate((v.shape * mat(AlphaShapeNoiseMultiplier)) * vfxAlphaNoise<N>(v)) * v.dissolve;
        float shaped = unlit * T.fresnelAlpha(vertexFresnel);
        float exposure = viewExposure();
        float alpha = vfxBlendAlpha(i, shaped, gap, exposure);
        return float4(F.apply(i, vfxBlendColor(recolored, shaped, glow, exposure)), alpha);
    }
};
