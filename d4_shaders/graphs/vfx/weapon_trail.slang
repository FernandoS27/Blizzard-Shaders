// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The weapon trails (V5 round 3, fork C): meshes that sweep behind a weapon, drawn forward.
// Two distortion maps move the maps by the actor's strength; a swipe, a second alpha, a shape
// and a noise make the alpha, which a dissolve cuts; the colour is read along a gradient by it
// (or from a colour map) and recoloured as the uber's, then laid unlit, lit by the simple light
// without shadows (`_med`), or lit (vfxBlendLit). The vertex program packs the UV sets two to
// a TEXCOORD from 8 (D4_VFX_PAIR_<role>). Root: roots/vfx/particle_ps.slang.

#include "prelude.slangh"
__include "graphs/vfx/actor_blend_lit";

/// The trail's own interpolants.
public struct VfxWeaponTrailLayout
{
    /// The plain trails' shape set (TEXCOORD7.xy).
    public static float2 shapeUv(Interpolants i) { return i.texcoord7().xy; }
    /// The second alpha's set, scrolled by Swipe Scroll-Shape V Offset.
    public static float2 scrolledUv(Interpolants i)
    {
        float2 uv = vfxPair(i, D4_VFX_PAIR_alpha2);
        return float2(uv.x, mat(SwipeScrollShapeVOffset) + uv.y);
    }
};

/// The trail's alpha before the vertex's: the shaped alpha, and the clamped noise the gradient
/// reads.
public struct VfxWeaponTrailShape
{
    public float shaped;
    public float noise;
};

/// How a trail's maps make its alpha, moved by the distortion's @p moved.
public interface IVfxWeaponTrailAlpha
{
    static VfxWeaponTrailShape shape(Interpolants i, float2 moved);
}

/// How the noise is taken toward white: clamped first (`_colorGradient_med`), clamped after
/// (the `_scrollingShapeWrap` and `_vertexAnim` forms), or not (`_colorSingle_med`).
public interface IVfxWeaponTrailWhite
{
    static float white(float noise);
}

public struct VfxWeaponTrailWhiteClamped : IVfxWeaponTrailWhite
{
    public static float white(float noise) { return towardOne(saturate(noise), mat(Noise1AlphaLerpToWhite)); }
};

public struct VfxWeaponTrailWhiteThenClamped : IVfxWeaponTrailWhite
{
    public static float white(float noise) { return saturate(towardOne(noise, mat(Noise1AlphaLerpToWhite))); }
};

public struct VfxWeaponTrailWhiteNone : IVfxWeaponTrailWhite
{
    public static float white(float noise) { return saturate(noise); }
};

/// The dissolve's amount, -1..1: the vertex's, or (`_prop_`) Alpha Dissolve.
public interface IVfxWeaponTrailDissolve
{
    static float amount(Interpolants i);
}

public struct VfxWeaponTrailDissolveVertex : IVfxWeaponTrailDissolve
{
    public static float amount(Interpolants i) { return toSigned(VfxLayout.dissolveAmount(i)); }
};

public struct VfxWeaponTrailDissolveMaterial : IVfxWeaponTrailDissolve
{
    public static float amount(Interpolants i) { return toSigned(mat(AlphaDissolve)); }
};

/// The sampler the shape and the second alpha take: the gradient's (s4 or s2, which the swipe
/// and the colour take too), or the noise's.
public interface IVfxWeaponTrailShapeSampler
{
    static float sample(Texture2D<float4> map, float2 uv);
}

public struct VfxWeaponTrailShapeOnGradient : IVfxWeaponTrailShapeSampler
{
    public static float sample(Texture2D<float4> map, float2 uv) { return sampleMapWith(map, gradientSampler, uv).x; }
};

public struct VfxWeaponTrailShapeOnNoise : IVfxWeaponTrailShapeSampler
{
    public static float sample(Texture2D<float4> map, float2 uv) { return sampleMapWith(map, vfxNoiseSampler, uv).x; }
};

/// Where the shape is read: moved by the distortion, or (`_colorSingle_med`) not.
public interface IVfxWeaponTrailShapeUv
{
    static float2 uv(Interpolants i, float2 moved);
}

public struct VfxWeaponTrailShapeMoved : IVfxWeaponTrailShapeUv
{
    public static float2 uv(Interpolants i, float2 moved) { return moved + vfxPair(i, D4_VFX_PAIR_shape); }
};

public struct VfxWeaponTrailShapeFixed : IVfxWeaponTrailShapeUv
{
    public static float2 uv(Interpolants i, float2 moved) { return vfxPair(i, D4_VFX_PAIR_shape); }
};

/// The scrolling forms: noise 1 and the dissolve moved, the swipe by the second alpha by the
/// shape (sampler @p S, set @p P) by the noise toward white (@p W), cut by the dissolve of
/// amount @p K.
public struct VfxWeaponTrailAlphaScrolling<W : IVfxWeaponTrailWhite, K : IVfxWeaponTrailDissolve,
                                           S : IVfxWeaponTrailShapeSampler, P : IVfxWeaponTrailShapeUv>
    : IVfxWeaponTrailAlpha
{
    public static VfxWeaponTrailShape shape(Interpolants i, float2 moved)
    {
        float noise1 = sampleMapWith(vfx::noiseMap1, vfxNoiseSampler, moved + vfxPair(i, D4_VFX_PAIR_noise1)).x;
        float dissolveMap = sampleMapWith(vfx::dissolveMap, vfxNoiseSampler, moved + vfxPair(i, D4_VFX_PAIR_dissolve)).x;
        float alpha2 = S.sample(vfx::alpha2Map, vfxPair(i, D4_VFX_PAIR_alpha2));
        float swipe = sampleMapWith(vfx::alphaSwipeMap, gradientSampler, vfxPair(i, D4_VFX_PAIR_swipe)).x;
        float shape = S.sample(vfx::shapeMap, P.uv(i, moved));

        float noise = noise1 * mat(AlphaNoiseMultiplier);
        float kept = saturate(powExp2(dissolveMap, mat(AlphaDissolvePowerMax)));
        float dissolve = saturate(K.amount(i) + kept);
        VfxWeaponTrailShape v;
        v.noise = saturate(noise);
        v.shaped = saturate(saturate((((swipe * alpha2) * shape) * W.white(noise)) * mat(AlphaShapeNoiseMultiplier)) * dissolve);
        return v;
    }
};

/// The plain trails (`vfx_actor_weaponTrail`, `_unlit`, `_blur`): the trail's noise by the
/// swipe, unmoved; the second alpha scrolled; the shape on the trail's own set, moved, through
/// the ramp's sampler (s0, as the game binds it); the dissolve unmoved, its amount the vertex's
/// by Alpha Dissolve.
public struct VfxWeaponTrailAlphaSwiped : IVfxWeaponTrailAlpha
{
    public static VfxWeaponTrailShape shape(Interpolants i, float2 moved)
    {
        float noiseMap = sampleMapWith(vfx::trailNoiseMap, vfxNoiseSampler, vfxPair(i, D4_VFX_PAIR_noise1)).x;
        float swipe = sampleMapWith(vfx::alphaSwipeMap, vfxNoiseSampler, vfxPair(i, D4_VFX_PAIR_swipe)).x;
        float dissolveMap = sampleMapWith(vfx::dissolveMap, vfxNoiseSampler, vfxPair(i, D4_VFX_PAIR_dissolve)).x;
        float alpha2 = sampleMapWith(vfx::alpha2Map, gradientSampler, VfxWeaponTrailLayout.scrolledUv(i)).x;
        float shape = sampleMapWith(vfx::shapeMap, rampSampler, moved + VfxWeaponTrailLayout.shapeUv(i)).x;

        float noise = (noiseMap * mat(AlphaNoiseMultiplier)) * swipe;
        float kept = saturate(powExp2(dissolveMap, mat(AlphaDissolvePowerMax)));
        float amount = (VfxLayout.dissolveAmount(i) * 2.0) * mat(AlphaDissolve) - 1.0;
        VfxWeaponTrailShape v;
        v.noise = saturate(noise);
        float dissolve = saturate(amount + kept);
        v.shaped = saturate(saturate(((shape * alpha2) * towardOne(v.noise, mat(Noise1AlphaLerpToWhite))) *
                                     mat(AlphaShapeNoiseMultiplier)) * dissolve);
        return v;
    }
};

/// The trail's colour before the vertex's and the tint, from its alpha @p a and the actor's
/// @p values.
public interface IVfxWeaponTrailColor
{
    static float3 color(Interpolants i, VfxWeaponTrailShape a, float3 values);
}

namespace diablo4::vfx
{
/// The gradient's U: the noise toward the shaped alpha by Color Dissolve Influence, brightened.
float weaponTrailGradientU(VfxWeaponTrailShape a)
{
    return saturate(((a.shaped - a.noise) * mat(ColorDissolveInfluence) + a.noise) * mat(ColorGradientUBrightness));
}

/// Emissive Multiply Contrast Factor by the shaped alpha by the emissive tint (on the second
/// alpha's set).
float weaponTrailTintedGlow(Interpolants i, float shaped)
{
    float tint = sampleMapWith(vfx::emissiveTintMap, gradientSampler, VfxWeaponTrailLayout.scrolledUv(i)).x;
    return (mat(EmissiveMultiplyContrastFactor) * shaped) * tint;
}

/// The normal map, tangent-space, on the normal's set moved by Normal 1's strength of the
/// distortion's @p moved.
float3 weaponTrailNormal(Interpolants i, float2 moved)
{
    float2 uv = moved * mat(UVDistortionNormal1Strength) + vfxPair(i, D4_VFX_PAIR_normal);
    return unpackNormal(sampleMap(vfx::normalMap, uv).xy);
}
} // namespace diablo4::vfx

/// The colour-gradient forms: V is 1 - Color Gradient V.
public struct VfxWeaponTrailGradientFixedV : IVfxWeaponTrailColor
{
    public static float3 color(Interpolants i, VfxWeaponTrailShape a, float3 values)
    {
        return sampleMapWith(vfx::gradientMap, gradientSampler, float2(vfx::weaponTrailGradientU(a), 1.0 - mat(ColorGradientV))).xyz;
    }
};

/// The plain trails: V is 1 - Color Gradient V by the actor's scale.
public struct VfxWeaponTrailGradientScaledV : IVfxWeaponTrailColor
{
    public static float3 color(Interpolants i, VfxWeaponTrailShape a, float3 values)
    {
        float v = 1.0 - mat(ColorGradientV) * values.z;
        return sampleMapWith(vfx::gradientMap, gradientSampler, float2(vfx::weaponTrailGradientU(a), v)).xyz;
    }
};

/// `_colorSingle_med`: the colour map, through the gradient's sampler.
public struct VfxWeaponTrailColorMapped : IVfxWeaponTrailColor
{
    public static float3 color(Interpolants i, VfxWeaponTrailShape a, float3 values)
    {
        return sampleMapWith(vfx::colorMap, gradientSampler, vfxPair(i, D4_VFX_PAIR_color)).xyz;
    }
};

/// What a weapon trail's tail is handed: its recoloured colour, the alpha the water and the
/// vertex alpha read, the glow before Emissive Multiplier, the actor's values, the distortion's
/// offset, the depth gap and the exposure.
public struct VfxWeaponTrailSurface
{
    public float3 recolored;
    public float shaped;
    public float glow;
    public float3 values;
    public float2 moved;
    public float gap;
    public float exposure;
};

/// The glow, and the alpha the vertex fresnel leaves.
public interface IVfxWeaponTrailGlow
{
    static float glow(Interpolants i, VfxWeaponTrailSurface s);
    static float shaped(Interpolants i, float shaped) { return shaped; }
}

/// Emissive by the shaped alpha by the actor's value.
public struct VfxWeaponTrailGlowShaped : IVfxWeaponTrailGlow
{
    public static float glow(Interpolants i, VfxWeaponTrailSurface s) { return (mat(Emissive) * s.shaped) * s.values.x; }
};

/// Emissive by the actor's value.
public struct VfxWeaponTrailGlowFlat : IVfxWeaponTrailGlow
{
    public static float glow(Interpolants i, VfxWeaponTrailSurface s) { return mat(Emissive) * s.values.x; }
};

/// `_fresnel_`: the flat glow by the vertex fresnel's emissive (y), the alpha by its alpha (x).
public struct VfxWeaponTrailGlowFresnel : IVfxWeaponTrailGlow
{
    public static float glow(Interpolants i, VfxWeaponTrailSurface s)
    {
        return vfxGlow(VfxWeaponTrailGlowFlat.glow(i, s), i.texcoord(D4_VFX_FRESNEL).y);
    }
    public override static float shaped(Interpolants i, float shaped)
    {
        float fresnel = mat(ZSwitchActorFresnelAlphaMethod) == FresnelMethod.None ? 1.0 : i.texcoord(D4_VFX_FRESNEL).x;
        return fresnel * shaped;
    }
};

/// The plain trails: the tinted glow by the actor's value.
public struct VfxWeaponTrailGlowTinted : IVfxWeaponTrailGlow
{
    public static float glow(Interpolants i, VfxWeaponTrailSurface s) { return vfx::weaponTrailTintedGlow(i, s.shaped) * s.values.x; }
};

/// `_blur`: the tinted glow alone.
public struct VfxWeaponTrailGlowTintedUnscaled : IVfxWeaponTrailGlow
{
    public static float glow(Interpolants i, VfxWeaponTrailSurface s) { return vfx::weaponTrailTintedGlow(i, s.shaped); }
};

/// How a weapon trail lays its colour over the scene.
public interface IVfxWeaponTrailTail
{
    static float4 finish(Interpolants i, VfxWeaponTrailSurface s);
}

/// Unlit: the uber's forward colour, then the fog @p F.
public struct VfxWeaponTrailUnlit<F : IVfxBlendFog> : IVfxWeaponTrailTail
{
    public static float4 finish(Interpolants i, VfxWeaponTrailSurface s)
    {
        return float4(F.apply(i, vfxBlendColor(s.recolored, s.shaped, s.glow, s.exposure)),
                      vfxBlendAlpha(i, s.shaped, s.gap, s.exposure));
    }
};

/// `_med`: the hostile tint toward Helltide's water is the albedo, the glow the emission, the
/// normal map on the mesh's tangent frame turned by @p F; lit by the simple light without
/// shadows, then fogged with the volumes.
public struct VfxWeaponTrailMed<F : IVfxLitFacing> : IVfxWeaponTrailTail
{
    public static float4 finish(Interpolants i, VfxWeaponTrailSurface s)
    {
        float alpha = vfxBlendAlpha(i, s.shaped, s.gap, s.exposure);
        float glowExposed = s.glow * mat(EmissiveMultiplier);
        float emission = (matOn(ExposureCompensationEnabled) ? glowExposed / s.exposure : glowExposed) *
                         mat(RemotePlayerAlphaFadeValue);
        float3 tinted = vfxHostileTint(s.recolored);
        float3 sea = scene::helltideWaterColor();
        float3 albedo = matOn(RecolorForHelltideWater) ? ((sea - tinted) + (sea * vfx::kWaterDarken) * s.shaped) * vfxWet() + tinted
                                                       : tinted;
        float3 n = normalize(tangentToView(vfxNormalIntensity(vfx::weaponTrailNormal(i, s.moved)), i));
        float3 lit = simplelight::shadeUnshadowed(i.viewPosition(), F.turn(n, i), saturate(albedo), saturate(mat(Metalness)),
                                                  emission);
        return float4(VfxBlendFogVolume.apply(i, lit), alpha);
    }
};

/// The plain trail lit (vfxBlendLit): the normal map on its set unmoved, Roughness and
/// Metalness, turned by @p F.
public struct VfxWeaponTrailLit<F : IVfxLitFacing> : IVfxWeaponTrailTail
{
    public static float4 finish(Interpolants i, VfxWeaponTrailSurface s)
    {
        float alpha = vfxBlendAlpha(i, s.shaped, s.gap, s.exposure);
        float3 normal = unpackNormal(sampleMap(vfx::normalMap, vfxPair(i, D4_VFX_PAIR_normal)).xy);
        return vfxBlendLit<F, VfxBlendLitPlain>(i, s.recolored, s.shaped, s.glow, s.exposure, alpha, normal, mat(Roughness),
                                                mat(Metalness));
    }
};

/// A weapon trail: the actor @p A, the alpha @p H, the colour @p C, the glow @p G, the tail @p T.
public struct VfxWeaponTrail<A : IVfxActor, H : IVfxWeaponTrailAlpha, C : IVfxWeaponTrailColor, G : IVfxWeaponTrailGlow,
                             T : IVfxWeaponTrailTail> : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        VfxWeaponTrailSurface s;
        s.values = A.values(i);
        s.moved = VfxDistortionTwoMaps.offset<A>(i, s.values) * mat(UVDistortionShapeStrength);
        VfxWeaponTrailShape a = H.shape(i, s.moved);
        float3 color = C.color(i, a, s.values);
        color = matOn(UseVertexColor) ? color * i.color0().xyz : color;
        s.recolored = vfxRecolor<A>(color * mat(ColorGlobalTint).xyz);
        s.shaped = G.shaped(i, a.shaped);
        s.glow = G.glow(i, s);
        s.gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        s.exposure = viewExposure();
        return T.finish(i, s);
    }
};
