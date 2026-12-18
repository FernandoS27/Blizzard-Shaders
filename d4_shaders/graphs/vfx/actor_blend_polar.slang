// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `vfx_actor_blend_uber_unlit_polar` (V5 round 3, fork L3): the skinned forward uber
// (graphs/vfx/actor_blend.slang) with its maps read around the centre of its uv0 as the polar
// particles' are (graphs/vfx/particle_gbuffer.slang): the noises, the distortion, the colour
// and the emissive mask at their polar points, the shape and the dissolve there or on their
// pairs by switch, the shape masked toward the centre. Its root is roots/vfx/particle_ps.slang.

#include "prelude.slangh"

__include "graphs/vfx/particle_gbuffer";

// The CBMatTex transform whose offset tiles the emissive mask's polar point.
#ifndef D4_VFX_MASK_TRANSFORM
#define D4_VFX_MASK_TRANSFORM 0
#endif

/// Where the polar actor keeps its uv0, its polar point's corner.
public struct VfxActorPolarLayout
{
    public static float2 corner(Interpolants i) { return i.texcoord7().xy; }
};

/// VfxParticlePolar on the actor's uv0, its maps moved by an actor's distortion.
struct VfxActorPolar
{
    float2 corner;
    float radius;
    float turns;

    static VfxActorPolar make(Interpolants i)
    {
        VfxActorPolar p;
        p.corner = VfxActorPolarLayout.corner(i);
        float x = p.corner.x * 2.0 - 1.0;
        float y = p.corner.y * 2.0 - 1.0;
        p.radius = sqrt(x * x + y * y);
        p.turns = angleTurns(y, x);
        return p;
    }

    /// VfxParticlePolar.at: the corner off UV pair @p pair, plus the radius by @p tiling.x and
    /// the turns by @p tiling.y, moved by @p offset by @p strength; @p turnsFirst adds the turns
    /// before the offset.
    float2 at<D : IVfxDistortion>(float2 pair, float2 tiling, float2 offset, float strength, bool turnsFirst)
    {
        float2 from = corner - pair;
        float y = turnsFirst ? from.y + turns * tiling.y : from.y;
        float2 moved = D.move(float2(from.x + radius * tiling.x, y), offset, strength);
        return float2(moved.x, turnsFirst ? moved.y : moved.y + turns * tiling.y);
    }
};

/// `_polar`'s distortion (`105`): the map at its polar point, by the actor's strengths.
public struct VfxDistortionPolar : IVfxDistortion
{
    public static float2 offset<A : IVfxActor>(Interpolants i, float3 values)
    {
        VfxActorPolar p = VfxActorPolar.make(i);
        float2 at = p.at<VfxDistortionOff>(vfxPair(i, D4_VFX_PAIR_distortion),
                                           float2(mat(DistortionMap1VTiling), mat(DistortionMap1UTiling)), float2(0.0, 0.0), 0.0,
                                           false);
        return A.distortion(values, toSigned(vfxPolarRead(vfx::distortionMap1, vfxNoiseSampler, at).xy));
    }
    public static float2 move(float2 uv, float2 offset, float strength) { return VfxDistortionMapped.move(uv, offset, strength); }
};

/// The polar actor's dissolve against @p amount: the map at its polar point where Use Polar
/// Dissolve is on, else on its pair; @p turnsFirst as VfxActorPolar.at (the program reads it
/// both ways, for the gradient and for the alpha).
float vfxActorPolarDissolve<D : IVfxDistortion>(Interpolants i, VfxActorPolar p, float2 offset, float amount, bool turnsFirst)
{
    float2 pair = vfxPair(i, D4_VFX_PAIR_dissolve);
    float2 at = p.at<D>(pair, float2(mat(DissolveMaskVTiling), mat(DissolveMaskUTiling)), offset, mat(UVDistortionDissolveStrength),
                        turnsFirst);
    float polar = vfxPolarRead(vfx::dissolveMap, vfxShapeSampler, at).x;
    float plain = sampleMapWith(vfx::dissolveMap, vfxNoiseSampler, D.move(pair, offset, mat(UVDistortionDissolveStrength))).x;
    return vfx::uberDissolve(amount, matOn(UsePolarDissolve) ? polar : plain);
}

/// The polar forward uber with distortion @p D: the skinned actor's values, noise 1 and 2,
/// alpha 1 (polar by Alpha 1 Use PolarUV, clamped, masked toward the centre by PolarUV Center
/// Mask), the colour map's alpha in the alpha, the fresnel's alpha (x) and emissive (y), the
/// plain fog.
public struct VfxActorBlendPolar<D : IVfxDistortion> : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float3 values = VfxActorSkinned.values(i);
        float2 offset = D.offset<VfxActorSkinned>(i, values);
        VfxActorPolar p = VfxActorPolar.make(i);
        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);

        float noise1 = vfxPolarRead(vfx::noiseMap1, vfxNoiseSampler,
                                    p.at<D>(vfxPair(i, D4_VFX_PAIR_noise1), float2(mat(Noise1VTiling), mat(Noise1UTiling)), offset,
                                            mat(UVDistortionNoise1Strength), false)).x;
        float noise2 = vfxPolarRead(vfx::noiseMap2, vfxNoiseSampler,
                                    p.at<D>(vfxPair(i, D4_VFX_PAIR_noise2), float2(mat(Noise2VTiling), mat(Noise2UTiling)), offset,
                                            mat(UVDistortionNoise2Strength), false)).x;
        float2 shapePair = vfxPair(i, D4_VFX_PAIR_shape);
        float2 shapeAt = vfxParticleAlpha1Clamped(p.at<D>(shapePair, float2(mat(Alpha1VTiling), mat(Alpha1UTiling)), offset,
                                                          mat(UVDistortionShapeStrength), true));
        float polar = vfxPolarReadAt(vfx::shapeMap, vfxShapeSampler, shapeAt, float2(1.0 - shapeAt.y, shapeAt.x)).x;
        float plain = sampleMap(vfx::shapeMap, vfxParticleAlpha1Clamped(D.move(shapePair, offset, mat(UVDistortionShapeStrength)))).x;
        float alpha1 = matOn(Alpha1UsePolarUV) ? polar : plain;
        float2 fromCentre = p.corner - 0.5;
        float centre = saturate((sqrt(fromCentre.x * fromCentre.x + fromCentre.y * fromCentre.y) - mat(SphereMask2DRadius)) /
                                (1.0 - mat(SphereMask2DHardness)));
        alpha1 = (alpha1 * centre - alpha1) * mat(PolarUVCenterMask) + alpha1;

        float amount = forward::uberDissolveAmount(VfxLayout.dissolveAmount(i), gap);
        float dissolve = vfxActorPolarDissolve<D>(i, p, offset, amount, false);
        float shapeNoise = mat(AlphaShapeNoiseMultiplier) * VfxNoiseTwo.shape(noise1, noise2);
        float shaped = saturate((alpha1 * shapeNoise - shapeNoise) * mat(ShapeMaskColorGradientInfluence) + shapeNoise);
        float colorMask = sampleMap(vfx::colorMaskMap, vfxPair(i, D4_VFX_PAIR_colorMask)).x;
        float under = 1.0 - mat(ColorGradientV) * values.z;
        float2 gradient = float2((shaped * dissolve - shaped) * mat(ColorDissolveInfluence) + shaped,
                                 (colorMask - under) * mat(ColorMaskAmountOnGradientV) + under);

        float2 colorAt = p.at<D>(vfxPair(i, D4_VFX_PAIR_color), float2(mat(Color1VTiling), mat(Color1UTiling)), offset,
                                 mat(UVDistortionColorStrength), false);
        float2 colorUv = mat(ZSwitchActorColorMethod) == ColorMethod.Gradient ? vfxGradientClamp(gradient)
                                                                             : float2(frac(1.0 - colorAt.y), frac(colorAt.x));
        float4 color = vfxPolarReadAt(vfx::colorMap, vfxShapeSampler, colorAt, colorUv);
        float3 rgb = matOn(UseVertexColor) ? color.xyz * i.color0().xyz : color.xyz;
        float3 recolored = vfxRecolor<VfxActorSkinned>(rgb * mat(ColorGlobalTint).xyz);

        float white1 = towardOne(noise1, mat(Noise1AlphaLerpToWhite));
        float white2 = towardOne(noise2, mat(Noise2AlphaLerpToWhite));
        float keep = vfxActorPolarDissolve<D>(i, p, offset, amount, true);
        float unlit = (keep * color.w) * saturate((mat(AlphaShapeNoiseMultiplier) * VfxNoiseTwo.alpha(white1, white2)) * alpha1);
        float4 vertexFresnel = i.texcoord(D4_VFX_FRESNEL);
        float shapedAlpha = unlit * VfxFormAlphaTest.fresnelAlpha(vertexFresnel);
        float2 maskTiling = uvTransformOffset(D4_VFX_MASK_TRANSFORM);
        float mask = vfxPolarRead(emissiveMaskMap, vfxShapeSampler, float2(p.radius * maskTiling.x, p.turns * maskTiling.y)).x * values.x;
        float glow = vfxGlow(mask, VfxFormAlphaTest.fresnelEmissive(vertexFresnel));
        float exposure = viewExposure();
        float alpha = vfxBlendAlpha(i, shapedAlpha, gap, exposure);
        return float4(VfxBlendFogPlain.apply(i, vfxBlendColor(recolored, shapedAlpha, glow, exposure)), alpha);
    }
};
