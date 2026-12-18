// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The unique forward ubers (V5 round 3, fork U): `vfx_actor_blend_uber_unlit`
// (graphs/vfx/actor_blend.slang) with one of its steps their own (IVfxBlendUnique):
//  - `vfx_actor_unique_prismatic`: the colour gradient runs along a fresnel of the surface's own
//    normal map, scrolled by the clock, and down the mesh's v;
//  - `vfx_actor_transparent_emissive_unlit_twoSided_UV2PolarDissolve`: the alpha dissolves along
//    the mesh's first UV set wrapped about its centre;
//  - `vfx_actor_unique_blend_unlit_vertexAnimation_ANDARIEL`: the alpha is swiped by a map;
//  - `vfx_actor_unique_eliminateArea`, drawn where the pass's stencil test lets it: its alpha has
//    no soft edge against the scene and no remote player's fade, and Helltide's water is not
//    darkened by its shape.
// The instanced ones' values ride TEXCOORD8 (flat, VfxActorFlatValues), their first UV set
// TEXCOORD7. The UV pairs are packed from TEXCOORD8 or 9 (D4_VFX_PAIR_<role>), the fresnel in the
// last TEXCOORD (D4_VFX_FRESNEL). Root: roots/vfx/particle_ps.slang.

#include "prelude.slangh"

// The polar dissolve's CBMatTex row.
#ifndef D4_MATTEX_POLAR_DISSOLVE
#define D4_MATTEX_POLAR_DISSOLVE 16
#endif

/// What a unique step reads of the shape node (VfxShape): alpha 1, the dissolve, the noises and
/// the colour gradient's point before the colour mask and the clamp (a step that takes its own
/// gradient reads no colour mask).
public struct VfxUniqueShape
{
    public float shape;
    public float dissolve;
    public float noise1;
    public float noise2;
    public float2 gradient;
};

namespace diablo4::uniqueBlend
{
/// The shape node's own point of the colour gradient: the uber's, its u by the fresnel's
/// scale @p scale, its v masked, clamped inside the map.
float2 plainGradient(Interpolants i, VfxUniqueShape v, float2 scale)
{
    return vfxGradientClamp(float2(scale.x * v.gradient.x, vfxBlendMaskedV(i, v.gradient.y)));
}

/// The fresnel of the normal map's view-space @p normal: 1 - N·V (folded for a double-sided
/// draw) by Fresnel Power and Slope Color Gradient, inverted by Fresnel Inverse.
float normalFresnel(Interpolants i, float3 normal)
{
    float3 v = -i.viewPosition();
    v = rsqrt(dot(v, v)) * v;
    v = rsqrt(dot(v, v)) * v;
    float nDotV = dot(v, rsqrt(dot(normal, normal)) * normal);
    float facing = (1.0 - nDotV) - (abs(nDotV) - nDotV) * (matOff(FresnelDoubleSided) ? 0.0 : 1.0);
    float scaled = saturate(powExp2(facing, mat(FresnelPowerColorGradient)) * mat(FresnelSlopeColorGradient));
    return invertBy(scaled, saturate(ceil(mat(FresnelInverseColorGradient))));
}

/// The polar dissolve: the dissolve map on the first UV set wrapped about its centre (its
/// turns reversed along u, its radius along v) through CBMatTex row D4_MATTEX_POLAR_DISSOLVE,
/// with the gradients of the radius and the seamless turns as the game takes them, through
/// the ramp's sampler; raised to Alpha Dissolve Power Max, plus the vertex's amount doubled
/// less 1.
float polarDissolve(Interpolants i)
{
    float2 p = toSigned(VfxFlatLayout.uv0(i));
    float radius = sqrt(p.y * p.y + p.x * p.x);
    float turns = angleTurns(p.y, p.x);
    float2 uv = matTexTransform(D4_MATTEX_POLAR_DISSOLVE, float2(1.0 - turns, radius));
    float2 g = float2(radius, seamlessTurns(turns));
    float map = vfx::dissolveMap.SampleGrad(rampSampler, uv, ddxCoarse(g), ddyCoarse(g)).x;
    return saturate((VfxLayout.dissolveAmount(i) * 2.0 - 1.0) + saturate(powExp2(map, mat(AlphaDissolvePowerMax))));
}
} // namespace diablo4::uniqueBlend

/// The step a unique uber takes its own way.
public interface IVfxBlendUnique
{
    /// The colour gradient's point from the shape node @p v and the fresnel's scale @p scale.
    static float2 gradient<N : IVfxNoise, D : IVfxDistortion>(Interpolants i, VfxUniqueShape v, float3 values, float2 offset,
                                                              float2 scale);
    /// The alpha's dissolve.
    static float dissolve(Interpolants i, VfxUniqueShape v) { return v.dissolve; }
    /// The shape's alpha the vertex alpha and Helltide's water read.
    static float shaped(Interpolants i, float shaped) { return shaped; }
    static float alpha(Interpolants i, float shaped, float gap, float exposure) { return vfxBlendAlpha(i, shaped, gap, exposure); }
    static float3 color(float3 recolored, float shaped, float glow, float exposure)
    {
        return vfxBlendColor(recolored, shaped, glow, exposure);
    }
}

/// The prismatic: the gradient's u the shape's, by the normal map's fresnel, dissolved, by
/// Color Gradient U Scalar and scrolled; its v the values' less, plus the mesh's v.
public struct VfxUniquePrismatic : IVfxBlendUnique
{
    public static float2 gradient<N : IVfxNoise, D : IVfxDistortion>(Interpolants i, VfxUniqueShape v, float3 values, float2 offset,
                                                                     float2 scale)
    {
        float2 normalUv = D.move(vfxPair(i, D4_VFX_PAIR_normal), offset, mat(UVDistortionNormal1Strength));
        float3 normal = tangentToView(unpackNormal(sampleMap(vfx::normalMap, normalUv).xy), i);
        float shapeNoise = mat(AlphaShapeNoiseMultiplier) * N.shape(v.noise1, v.noise2);
        float shaped = uniqueBlend::normalFresnel(i, normal) *
                       saturate((v.shape * shapeNoise - shapeNoise) * mat(ShapeMaskColorGradientInfluence) + shapeNoise);
        float along = (shaped * v.dissolve - shaped) * mat(ColorDissolveInfluence) + shaped;
        return vfxGradientClamp(float2(scene::time() * mat(ColorGradientUScrollSpeed) + mat(ColorGradientUScalar) * along,
                                       (1.0 - mat(ColorGradientV) * values.z) +
                                           mat(ColorGradientVMeshContribution) * VfxFlatLayout.uv0(i).y));
    }
};

/// The polar dissolve (uniqueBlend::polarDissolve).
public struct VfxUniquePolarDissolve : IVfxBlendUnique
{
    public static float2 gradient<N : IVfxNoise, D : IVfxDistortion>(Interpolants i, VfxUniqueShape v, float3 values, float2 offset,
                                                                     float2 scale)
    {
        return uniqueBlend::plainGradient(i, v, scale);
    }
    public override static float dissolve(Interpolants i, VfxUniqueShape v) { return uniqueBlend::polarDissolve(i); }
};

/// The swipe: the alpha by the swipe map (`16`) offset by Alpha Gradient Swipe (-1..1),
/// smoothstepped between Alpha Swipe Falloff Min and Max (VfxParticleSwipeMapped's).
public struct VfxUniqueSwipe : IVfxBlendUnique
{
    public static float2 gradient<N : IVfxNoise, D : IVfxDistortion>(Interpolants i, VfxUniqueShape v, float3 values, float2 offset,
                                                                     float2 scale)
    {
        return uniqueBlend::plainGradient(i, v, scale);
    }
    public override static float shaped(Interpolants i, float shaped)
    {
        float swipe = saturate(toSigned(mat(AlphaGradientSwipe)) + sampleMap(vfx::alphaSwipeMap, vfxPair(i, D4_VFX_PAIR_swipe)).x);
        float t = saturate((swipe - mat(AlphaSwipeFalloffMin)) / (mat(AlphaSwipeFalloffMax) - mat(AlphaSwipeFalloffMin)));
        return shaped * saturate(smoothCurve(t));
    }
};

/// The elimination area: the alpha with no soft edge and no remote player's fade; the colour
/// with Helltide's water plain.
public struct VfxUniqueEliminateArea : IVfxBlendUnique
{
    public static float2 gradient<N : IVfxNoise, D : IVfxDistortion>(Interpolants i, VfxUniqueShape v, float3 values, float2 offset,
                                                                     float2 scale)
    {
        return uniqueBlend::plainGradient(i, v, scale);
    }
    public override static float alpha(Interpolants i, float shaped, float gap, float exposure)
    {
        float alpha = saturate((mat(AlphaBrightnessGlobal) * mat(DruidHumanFormAlpha)) *
                               (matOn(UseVertexAlpha) ? shaped * i.color0().w : shaped));
        return forward::thresholded(saturate((alpha * i.color1().x) * forward::exposureAlpha(exposure)));
    }
    public override static float3 color(float3 recolored, float shaped, float glow, float exposure)
    {
        float3 albedo = vfxHostileTint(recolored);
        float3 color = vfxWaterAlbedo(matOn(ExposureCompensationEnabled) ? albedo / exposure : albedo);
        float emission = (glow * mat(EmissiveMultiplier)) * mat(RemotePlayerAlphaFadeValue);
        return (scene::emissionScale() * emission) * color + color;
    }
};

/// VfxActorBlendUnlit with step @p U its own: values @p A, noise @p N, distortion @p D, what
/// the vertex fresnel scales @p T, and the fog @p F.
public struct VfxActorBlendUnique<A : IVfxActor, N : IVfxNoise, D : IVfxDistortion, T : IVfxTestedForm, F : IVfxBlendFog,
                                  U : IVfxBlendUnique> : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float3 values = A.values(i);
        float2 offset = D.offset<A>(i, values);
        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        VfxShape node = vfxBlendShapeUnmasked<N, D>(i, values, offset, vfxBlendSoftness(gap));
        VfxUniqueShape v = { node.shape, node.dissolve, node.noise1, node.noise2, node.gradient };
        float4 vertexFresnel = i.texcoord(D4_VFX_FRESNEL);
        float2 scale = T.fresnelColor(vertexFresnel);
        float2 gradient = U.gradient<N, D>(i, v, values, offset, scale);
        float glow = vfxGlow(vfxEmissiveMask(i, values), T.fresnelEmissive(vertexFresnel));

        float2 colorUv = D.move(vfxPair(i, D4_VFX_PAIR_color), offset, mat(UVDistortionColorStrength));
        bool graded = mat(ZSwitchActorColorMethod) == ColorMethod.Gradient;
        float3 color = sampleMapWith(vfx::colorMap, vfxNoiseSampler, graded ? gradient : colorUv).xyz;
        color = graded ? color : scale.y * color;
        color = matOn(UseVertexColor) ? color * i.color0().xyz : color;
        float3 recolored = vfxRecolor<A>(color * mat(ColorGlobalTint).xyz);

        float unlit = saturate((v.shape * mat(AlphaShapeNoiseMultiplier)) * vfxAlphaNoise<N>(node)) * U.dissolve(i, v);
        float shaped = U.shaped(i, unlit * T.fresnelAlpha(vertexFresnel));
        float exposure = viewExposure();
        float alpha = U.alpha(i, shaped, gap, exposure);
        return float4(F.apply(i, U.color(recolored, shaped, glow, exposure)), alpha);
    }
};
