// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The effect decals' uber (V7), `vfx_decal_uber_lit*` and `_unlit*`: a shape (`12`) under one or
// two scrolling noises, cut by a dissolve and a swipe, coloured along a gradient or by a map of
// its own. The lit ones lay a normal, a roughness and a glow over the G-buffer as well. Each
// shader is one choice of the parts below. Its roots are in roots/vfx/decal_ps.slang.

#include "prelude.slangh"

/// Where a decal's maps read.
public interface IVfxDecalMaps
{
    __init(DecalPixel p);
    /// The map on UV set @p set, which the distortion moves as far as @p strength.
    float2 uv(int set, float strength);
}

public struct VfxDecalMapsStill : IVfxDecalMaps
{
    DecalPixel pixel;
    public __init(DecalPixel p) { pixel = p; }
    public float2 uv(int set, float strength) { return pixel.uv(set); }
};

/// Moved by the distortion map (`105`), by the material's strength.
public struct VfxDecalMapsDistorted : IVfxDecalMaps
{
    DecalPixel pixel;
    float2 offset;
    public __init(DecalPixel p)
    {
        pixel = p;
        float2 map = toSigned(sampleMapWith(vfx::distortionMap1, vfxNoiseSampler, p.uv(D4_VFX_PAIR_distortion)).xy);
        offset = float2((map.x * mat(UVDistortion1UStrength)) * mat(UVDistortionGlobalStrength),
                        (map.y * mat(UVDistortion1VStrength)) * mat(UVDistortionGlobalStrength));
    }
    public float2 uv(int set, float strength) { return offset * strength + pixel.uv(set); }
};

/// ... by the decal's, in the shaders that swipe nothing with it. With StrengthsFirst the two
/// strengths multiply first along U too, as along V: the last bits hang on it.
public struct VfxDecalMapsDriven<let StrengthsFirst : bool> : IVfxDecalMaps
{
    DecalPixel pixel;
    float2 offset;
    public __init(DecalPixel p)
    {
        pixel = p;
        float2 map = toSigned(sampleMapWith(vfx::distortionMap1, vfxNoiseSampler, p.uv(D4_VFX_PAIR_distortion)).xy);
        float u = StrengthsFirst ? (decal::strength() * mat(UVDistortion1UStrength)) * map.x
                                 : (map.x * decal::strength()) * mat(UVDistortion1UStrength);
        offset = float2(u, (decal::strength() * mat(UVDistortion1VStrength)) * map.y);
    }
    public float2 uv(int set, float strength) { return offset * strength + pixel.uv(set); }
};

/// The noise over the shape: noise 1 (`97`), or noise 1 and 2 (`98`) by Noise Uber Blend Mode.
public interface IVfxDecalNoise
{
    /// Whether noise 2 is read at all.
    static const bool kTwo;
    /// Noise 1 (x) and 2 (y).
    static float2 sample<A : IVfxDecalMaps>(A at);
    /// @p noise as the colour's gradient takes it, and lerped toward white, as the alpha does.
    static float even(float2 noise);
    static float whitened(float2 noise);
}

float vfxDecalNoise1<A : IVfxDecalMaps>(A at)
{
    float2 uv = at.uv(D4_VFX_PAIR_noise1, mat(UVDistortionNoise1Strength));
    return sampleMapWith(vfx::noiseMap1, vfxNoiseSampler, uv).x;
}

public struct VfxDecalNoiseOne : IVfxDecalNoise
{
    public static const bool kTwo = false;
    public static float2 sample<A : IVfxDecalMaps>(A at) { return float2(vfxDecalNoise1(at), 0.0); }
    public static float even(float2 noise) { return noise.x; }
    public static float whitened(float2 noise) { return towardOne(noise.x, mat(Noise1AlphaLerpToWhite)); }
};

public struct VfxDecalNoiseTwo : IVfxDecalNoise
{
    public static const bool kTwo = true;
    public static float2 sample<A : IVfxDecalMaps>(A at)
    {
        float2 uv = at.uv(D4_VFX_PAIR_noise2, mat(UVDistortionNoise2Strength));
        float noise2 = sampleMapWith(vfx::noiseMap2, vfxNoiseSampler, uv).x;
        return float2(vfxDecalNoise1(at), noise2);
    }
    public static float even(float2 noise) { return saturate(vfxNoiseBlend(noise.x, noise.y)); }
    public static float whitened(float2 noise)
    {
        float white1 = towardOne(noise.x, mat(Noise1AlphaLerpToWhite));
        float white2 = towardOne(noise.y, mat(Noise2AlphaLerpToWhite));
        return saturate(vfxNoiseBlend(white1, white2));
    }
};

float vfxDecalShapeMap<A : IVfxDecalMaps>(A at)
{
    float2 uv = at.uv(D4_VFX_PAIR_shape, mat(UVDistortionShapeStrength));
    return vfx::shapeMap.SampleBias(vfxShapeSampler, uv, scene::mipBias() - 2.0).x;
}

/// The decal's shape (`12`) under its noise.
public interface IVfxDecalShape
{
    static float sample<A : IVfxDecalMaps>(A at);
    /// What the colour's gradient takes of @p shape under @p noise.
    static float gradient(float shape, float noise);
    /// The alpha where the colour reads no shape: the shape under @p whitened.
    static float alpha<A : IVfxDecalMaps>(A at, float whitened);
}

/// The gradient takes the noise, by the shape as far as Shape Mask Color Gradient Influence says.
public struct VfxDecalShapeSoft : IVfxDecalShape
{
    public static float sample<A : IVfxDecalMaps>(A at) { return vfxDecalShapeMap(at); }
    public static float gradient(float shape, float noise)
    {
        float shapeNoise = noise * mat(AlphaShapeNoiseMultiplier);
        return saturate((shape * shapeNoise - shapeNoise) * mat(ShapeMaskColorGradientInfluence) + shapeNoise);
    }
    public static float alpha<A : IVfxDecalMaps>(A at, float whitened)
    {
        float over = whitened * mat(AlphaShapeNoiseMultiplier);
        return saturate(over * sample(at));
    }
};

/// The gradient takes their product, and the decal is nothing at all where the shape is empty
/// (the `_noUVDist` shaders and those with a PBR set).
public struct VfxDecalShapeCut : IVfxDecalShape
{
    public static float sample<A : IVfxDecalMaps>(A at)
    {
        float shape = vfxDecalShapeMap(at);
        portableClip(shape - kShapeCutoff);
        return shape;
    }
    public static float gradient(float shape, float noise)
    {
        return saturate((shape * noise) * mat(AlphaShapeNoiseMultiplier));
    }
    public static float alpha<A : IVfxDecalMaps>(A at, float whitened)
    {
        return saturate((sample(at) * whitened) * mat(AlphaShapeNoiseMultiplier));
    }
};

/// The decal's colour before its recolour, and its shape's alpha.
public interface IVfxDecalColor
{
    /// @p keep is what the dissolve leaves.
    static float4 paint<A : IVfxDecalMaps, N : IVfxDecalNoise, H : IVfxDecalShape>(A at, float keep);
}

/// Along the gradient (`11`): U by the shape under the noise and, as far as Color Dissolve
/// Influence, by the dissolve; V by the decal.
public struct VfxDecalColorGradient : IVfxDecalColor
{
    public static float4 paint<A : IVfxDecalMaps, N : IVfxDecalNoise, H : IVfxDecalShape>(A at, float keep)
    {
        float2 noise = N.sample(at);
        float shape = H.sample(at);
        float shaped = H.gradient(shape, N.even(noise));
        float u = (shaped * keep - shaped) * mat(ColorDissolveInfluence) + shaped;
        float3 color = sampleMapWith(vfx::colorMap, vfxShapeSampler, float2(u, 1.0 - decal::gradientV())).xyz;
        return float4(color, saturate((shape * mat(AlphaShapeNoiseMultiplier)) * N.whitened(noise)));
    }
};

/// The map across the decal.
public struct VfxDecalColorMapped : IVfxDecalColor
{
    public static float4 paint<A : IVfxDecalMaps, N : IVfxDecalNoise, H : IVfxDecalShape>(A at, float keep)
    {
        float2 uv = at.uv(D4_VFX_PAIR_color, mat(UVDistortionColorStrength));
        float3 color = sampleMapWith(vfx::colorMap, vfxNoiseSampler, uv).xyz;
        return float4(color, H.alpha(at, N.whitened(N.sample(at))));
    }
};

/// What else cuts the decal.
public interface IVfxDecalMask
{
    /// The swipe's part (`16`), driven by the decal's strength.
    static float swipe(DecalPixel p);
    /// The alpha @p alpha as the view keeps it.
    static float finish(DecalPixel p, float alpha);
}

/// The decal's own alpha and the exposure's over @p alpha.
float vfxDecalExposed(float alpha) { return saturate((alpha * decal::alpha()) * forward::exposureAlpha(viewExposure())); }

/// ... on the navmesh alone where the material says so, over its threshold.
float vfxDecalGrounded(DecalPixel p, float alpha)
{
    return forward::thresholded(vfxDecalExposed(decal::onNavmesh(p, alpha))) * mat(RemotePlayerAlphaFadeValue);
}

public struct VfxDecalMaskSwiped : IVfxDecalMask
{
    public static float swipe(DecalPixel p)
    {
        float map = sampleMap(vfx::alphaSwipeMap, p.uv(D4_VFX_PAIR_swipe)).x;
        float edge = saturate(toSigned(decal::strength()) + map) - mat(AlphaSwipeFalloffMin);
        return saturate(smoothCurve(saturate(edge / (mat(AlphaSwipeFalloffMax) - mat(AlphaSwipeFalloffMin)))));
    }
    public static float finish(DecalPixel p, float alpha) { return vfxDecalGrounded(p, alpha); }
};

public struct VfxDecalMaskGrounded : IVfxDecalMask
{
    public static float swipe(DecalPixel p) { return 1.0; }
    public static float finish(DecalPixel p, float alpha) { return vfxDecalGrounded(p, alpha); }
};

public struct VfxDecalMaskNone : IVfxDecalMask
{
    public static float swipe(DecalPixel p) { return 1.0; }
    public static float finish(DecalPixel p, float alpha) { return vfxDecalExposed(alpha); }
};

/// What the lit and the unlit graph share: the decal's colour and its alpha.
public struct VfxDecalPaint
{
    public float3 color;
    /// Before anything but the material cuts it, for the normal the dissolve flattens.
    public float edge;
    public float alpha;
};

public interface IVfxDecalPaint
{
    static VfxDecalPaint paint<A : IVfxDecalMaps>(DecalPixel p, A at);
}

public struct VfxDecalPainted<N : IVfxDecalNoise, H : IVfxDecalShape, C : IVfxDecalColor, M : IVfxDecalMask> : IVfxDecalPaint
{
    public static VfxDecalPaint paint<A : IVfxDecalMaps>(DecalPixel p, A at)
    {
        VfxDecalPaint o;
        float2 dissolveUv = at.uv(D4_VFX_PAIR_dissolve, mat(UVDistortionDissolveStrength));
        float dissolve = sampleMapWith(vfx::dissolveMap, vfxNoiseSampler, dissolveUv).x;
        float keep = vfx::uberDissolve(decal::dissolveAmount(), dissolve);
        float4 painted = C.paint<A, N, H>(at, keep);
        o.color = vfxHostileTint(vfx::damageRemap(vfx::grade(painted.xyz * decal::color())));
        o.edge = ((painted.w * keep) * M.swipe(p)) * mat(AlphaBrightnessGlobal);
        o.alpha = M.finish(p, saturate(o.edge));
        return o;
    }
};

/// The lit decals' normal, in tangent space.
public interface IVfxDecalRelief
{
    static float3 normal<A : IVfxDecalMaps>(DecalPixel p, A at, Interpolants i, VfxDecalPaint paint);
}

float3 vfxDecalNormalMap<A : IVfxDecalMaps>(A at)
{
    return unpackNormal(sampleMap(vfx::normalMap, at.uv(D4_VFX_PAIR_normal, mat(UVDistortionNormal1Strength))).xy);
}

/// The box's own.
public struct VfxDecalReliefNone : IVfxDecalRelief
{
    public static float3 normal<A : IVfxDecalMaps>(DecalPixel p, A at, Interpolants i, VfxDecalPaint paint) { return decal::boxNormal(i); }
};

/// The normal map (`47`), by Normal Intensity.
public struct VfxDecalReliefMapped : IVfxDecalRelief
{
    public static float3 normal<A : IVfxDecalMaps>(DecalPixel p, A at, Interpolants i, VfxDecalPaint paint)
    {
        return decal::viewNormal(i, vfx::normalIntensity(vfxDecalNormalMap(at)));
    }
};

/// The map taken for view space as it is: the distorted glowing shader turns it by no frame.
public struct VfxDecalReliefUnturned : IVfxDecalRelief
{
    public static float3 normal<A : IVfxDecalMaps>(DecalPixel p, A at, Interpolants i, VfxDecalPaint paint)
    {
        return normalize(vfx::normalIntensity(vfxDecalNormalMap(at)));
    }
};

/// The map with a second (`48`) laid over it, whole before Normal Intensity.
public struct VfxDecalReliefDetailed : IVfxDecalRelief
{
    public static float3 normal<A : IVfxDecalMaps>(DecalPixel p, A at, Interpolants i, VfxDecalPaint paint)
    {
        float3 detail = unpackNormal(sampleMap(vfx::detailNormalMap, at.uv(D4_VFX_PAIR_detailNormal, mat(UVDistortionNormal2Strength))).xy);
        float3 base = vfxDecalNormalMap(at);
        float3 laid = float3(base.xy * detail.z + base.z * detail.xy, base.z * detail.z);
        float scale = rsqrt(dot(laid, laid));
        float3 normal = float3((laid.xy * mat(NormalIntensity)) * scale, (laid.z * scale - 1.0) * mat(NormalIntensity) + 1.0);
        return decal::viewNormal(i, normal);
    }
};

/// The map with its rim turned out where the dissolve has eaten the decal thin, by Normal Blend
/// Thickness and Sharpness.
public struct VfxDecalReliefDissolved : IVfxDecalRelief
{
    public static float3 normal<A : IVfxDecalMaps>(DecalPixel p, A at, Interpolants i, VfxDecalPaint paint)
    {
        float3 mapped = vfxDecalNormalMap(at);
        float thickness = saturate(powExp2(saturate(paint.edge / mat(NormalBlendThickness)), mat(NormalBlendSharpness)));
        float3 turned = float3(mapped.xy, thickness * mapped.z);
        float whole = sqrt((mapped.y * mapped.y + mapped.z * mapped.z) + mapped.x * mapped.x);
        return decal::viewNormal(i, vfx::normalIntensity((rsqrt(dot(turned, turned)) * turned) * whole));
    }
};

/// The lit decals' roughness (x) and occlusion (y).
public interface IVfxDecalFinish
{
    static float2 roughnessAo(DecalPixel p);
}

public struct VfxDecalFinishPlain : IVfxDecalFinish
{
    public static float2 roughnessAo(DecalPixel p) { return float2(mat(Roughness), 1.0); }
};

public struct VfxDecalFinishAo : IVfxDecalFinish
{
    public static float2 roughnessAo(DecalPixel p)
    {
        return float2(mat(Roughness), sampleMap(ao, p.uv(D4_VFX_PAIR_ao)).x);
    }
};

public struct VfxDecalFinishRoughnessAo : IVfxDecalFinish
{
    public static float2 roughnessAo(DecalPixel p)
    {
        return float2(sampleMap(roughness, p.uv(D4_VFX_PAIR_roughness)).x * mat(Roughness),
                      sampleMap(ao, p.uv(D4_VFX_PAIR_ao)).x);
    }
};

public struct VfxDecalFinishRoughness : IVfxDecalFinish
{
    public static float2 roughnessAo(DecalPixel p)
    {
        return float2(sampleMap(vfx::roughnessMap, p.uv(D4_VFX_PAIR_roughness)).x * mat(Roughness), 1.0);
    }
};

/// The decal's glow, before the alpha masks it.
public interface IVfxDecalGlow
{
    static float glow<A : IVfxDecalMaps>(DecalPixel p, A at);
}

public struct VfxDecalGlowEven : IVfxDecalGlow
{
    public static float glow<A : IVfxDecalMaps>(DecalPixel p, A at) { return decal::glow(); }
};

/// By the emissive mask (`86`).
public struct VfxDecalGlowMasked : IVfxDecalGlow
{
    public static float glow<A : IVfxDecalMaps>(DecalPixel p, A at)
    {
        return sampleMap(emissiveMaskMap, p.uv(D4_VFX_PAIR_emissive)).x * decal::glow();
    }
};

/// By the effects' own (`201`), which the distortion moves.
public struct VfxDecalGlowMoved : IVfxDecalGlow
{
    public static float glow<A : IVfxDecalMaps>(DecalPixel p, A at)
    {
        float2 uv = at.uv(D4_VFX_PAIR_emissive, mat(UVDistortionEmissiveMapStrength));
        return sampleMapWith(vfx::emissiveGlowMask, vfxNoiseSampler, uv).x * decal::glow();
    }
};

/// The lit uber.
public struct VfxDecalUber<A : IVfxDecalMaps, P : IVfxDecalPaint, R : IVfxDecalRelief, F : IVfxDecalFinish, E : IVfxDecalGlow>
    : IVfxDecalGraph
{
    public static DecalSurface evaluate(DecalPixel p, Interpolants i)
    {
        A at = A(p);
        VfxDecalPaint paint = P.paint(p, at);
        float2 finish = F.roughnessAo(p);
        DecalSurface s;
        s.albedo = paint.color;
        s.roughness = finish.x;
        s.metal = gbuffer::encodeMetal(mat(Metalness));
        s.ao = finish.y;
        s.normal = R.normal(p, at, i, paint);
        s.emission = mat(RemotePlayerAlphaFadeValue) * (decal::maskedGlow(E.glow(p, at), paint.alpha) / viewExposure());
        s.alpha = paint.alpha;
        return s;
    }
};

/// The unlit uber: its colour over the exposure, and its glow on top by the scene's emission scale.
public struct VfxDecalUberUnlit<A : IVfxDecalMaps, P : IVfxDecalPaint, E : IVfxDecalGlow> : IVfxDecalForwardGraph
{
    public static float4 evaluate(DecalPixel p, Interpolants i)
    {
        A at = A(p);
        VfxDecalPaint paint = P.paint(p, at);
        float glow = mat(RemotePlayerAlphaFadeValue) * decal::maskedGlow(E.glow(p, at), paint.alpha);
        float3 color = paint.color / viewExposure();
        return float4((glow * color) * scene::emissionScale() + color, paint.alpha);
    }
};
