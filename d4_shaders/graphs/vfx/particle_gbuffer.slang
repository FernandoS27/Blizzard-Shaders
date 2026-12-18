// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The VFX uber's G-buffer particle (V4): `vfx_particle_gBuffer_uber_lit` and its siblings,
// the forward particle's maps and recolour (graphs/vfx/particle.slang) written into the
// G-buffer and lit by the deferred lights. The polar forms (`_polar`, `_dissolveNormal_polarUV`)
// read their maps around the quad's centre. Its root is roots/vfx/particle_gbuffer_ps.slang.

#include "prelude.slangh"

__include "graphs/vfx/particle";

// The UV pairs are packed as the forward particle's (vfxParticlePair, D4_VFX_PAIR_<name>), each
// shader in its own order (tools/d4_shaders_cfg.py); the values sit in the TEXCOORD after them
// (D4_VFX_FRESNEL - 1, as there), a polar form's corner just before the values.

/// What else the G-buffer particle's vertex program writes.
public struct VfxParticleGBufferLayout
{
    /// The view-space normal, and the dissolve amount beside it.
    [ForceInline] public static float3 viewNormal(Interpolants i) { return i.texcoord2().xyz; }
    [ForceInline] public static float dissolveAmount(Interpolants i) { return i.texcoord2().w; }
    /// The view-space tangent, w the bitangent's sign.
    [ForceInline] public static float4 viewTangent(Interpolants i) { return i.texcoord3(); }
    /// A polar form's quad corner, 0..1 (v down).
    [ForceInline] public static float2 corner(Interpolants i) { return i.texcoord(D4_VFX_FRESNEL - 2).xy; }
};

/// The dissolve's keep, 0..1: the forward's without its soft edge against the scene.
float vfxParticleGBufferKeep<D : IVfxParticleDistortion>(Interpolants i, float2 offset)
{
    float2 uv = D.move(vfxParticlePair(i, D4_VFX_PAIR_dissolve), offset, mat(UVDistortionDissolveStrength));
    float value = sampleMapWith(vfx::dissolveMap, vfxNoiseSampler, uv).x;
    return vfx::uberDissolve(VfxParticleGBufferLayout.dissolveAmount(i), value);
}

/// Alpha 1 as the noises and the dye read it.
public interface IVfxParticleGBufferShape
{
    static float alpha1(Interpolants i, float alpha1);
}

public struct VfxParticleShapePlain : IVfxParticleGBufferShape
{
    public static float alpha1(Interpolants i, float alpha1) { return alpha1; }
};

/// `_dithered`: alpha 1 kept whole where it reaches the pixel's dither threshold, else none.
public struct VfxParticleShapeDithered : IVfxParticleGBufferShape
{
    public static float alpha1(Interpolants i, float alpha1)
    {
        return alpha1 >= ditherThreshold(i.position().xy) ? 1.0 : 0.0;
    }
};

/// How a form reads its shape, dissolve and colour maps.
public interface IVfxParticleGBufferForm
{
    /// Alpha 1, before the noises.
    static float alpha1<D : IVfxParticleDistortion>(Interpolants i, float2 offset);
    /// The dissolve's keep, 0..1.
    static float keep<D : IVfxParticleDistortion>(Interpolants i, float2 offset);
    /// The colour map, or the colour gradient at @p gradient.
    static float4 color<D : IVfxParticleDistortion>(Interpolants i, float2 offset, float2 gradient);
}

/// The uber's: the shape read with a bias (clipped where empty), the colour on its UV pair.
public struct VfxParticleFormUber<S : IVfxParticleGBufferShape> : IVfxParticleGBufferForm
{
    public static float alpha1<D : IVfxParticleDistortion>(Interpolants i, float2 offset)
    {
        float2 shapeUv = D.move(vfxParticlePair(i, D4_VFX_PAIR_shape), offset, mat(UVDistortionShapeStrength));
        float shape = vfx::shapeMap.SampleBias(vfxShapeSampler, shapeUv, scene::mipBias() - 2.0).x;
        float alpha1 = matOn(Alpha1Inverse) ? 1.0 - shape : shape;
        portableClip(alpha1 - kShapeCutoff);
        return S.alpha1(i, alpha1);
    }
    public static float keep<D : IVfxParticleDistortion>(Interpolants i, float2 offset)
    {
        return vfxParticleGBufferKeep<D>(i, offset);
    }
    public static float4 color<D : IVfxParticleDistortion>(Interpolants i, float2 offset, float2 gradient)
    {
        float2 uv = mat(ZSwitchParticleColorMethod) == ColorMethod.Gradient ?
                        vfxGradientClamp(gradient) :
                        D.move(vfxParticlePair(i, D4_VFX_PAIR_color), offset, mat(UVDistortionShapeStrength));
        return sampleMapWith(vfx::colorMap, vfxNoiseSampler, uv);
    }
};

/// The colour map's colour tinted by the material and the vertex, and the glow's mask.
public interface IVfxParticleGBufferColor
{
    /// The emissive mask (0 without one).
    static float mask<D : IVfxParticleDistortion>(Interpolants i, float2 offset);
    static float3 tinted(Interpolants i, float3 color, float mask);
    /// What scales the vertex's glow, from the mask and the shaped alpha @p shaped.
    static float glow(float mask, float shaped);
}

/// The map's colour; the glow masked by the shaped alpha by Mask Emissive By Alpha (none
/// where the shader lacks it).
public struct VfxParticleColorPlain : IVfxParticleGBufferColor
{
    public static float mask<D : IVfxParticleDistortion>(Interpolants i, float2 offset) { return 0.0; }
    public static float3 tinted(Interpolants i, float3 color, float mask)
    {
        return (mat(ColorGlobalTint).xyz * i.color0().xyz) * color;
    }
    public static float glow(float mask, float shaped) { return mat(MaskEmissiveByAlpha) * (shaped - 1.0) + 1.0; }
};

/// `_emissive`: the emissive mask (`201`) takes the colour toward Emissive Color, and masks
/// the glow. With noise 2 (@p TintLast) the game's compiler laid the tint on last.
public struct VfxParticleColorEmissive<let TintLast : bool> : IVfxParticleGBufferColor
{
    public static float mask<D : IVfxParticleDistortion>(Interpolants i, float2 offset)
    {
        float2 uv = D.move(vfxParticlePair(i, D4_VFX_PAIR_emissive), offset, mat(UVDistortionEmissiveMapStrength));
        return sampleMap(vfx::emissiveTintMap, uv).x;
    }
    public static float3 tinted(Interpolants i, float3 color, float mask)
    {
        float3 lit = (mat(EmissiveColor).xyz - color) * (mask * mat(EmissiveColorLerp)) + color;
        return TintLast ? (lit * i.color0().xyz) * mat(ColorGlobalTint).xyz : (mat(ColorGlobalTint).xyz * i.color0().xyz) * lit;
    }
    public static float glow(float mask, float shaped) { return mask; }
};

/// What the G-buffer particle's forms share before their tail: the shape under the noises,
/// the dissolve, the colour and the uber's recolour.
struct VfxParticleGBufferFront
{
    float2 offset;
    /// Alpha 1 under the noises, and the alpha's shape.
    float shaped;
    float shapeAlpha;
    float keep;
    float colorAlpha;
    /// The recoloured albedo before Helltide's water.
    float3 base;
    float glow;
    float3 values;
};

VfxParticleGBufferFront vfxParticleGBufferFront<F : IVfxParticleGBufferForm, D : IVfxParticleDistortion,
                                                N : IVfxParticleNoise, C : IVfxParticleGBufferColor>(Interpolants i)
{
    VfxParticleGBufferFront f;
    f.offset = D.offset(i);
    float2 noise = N.sample<D>(i, f.offset);
    float alpha1 = F.alpha1<D>(i, f.offset);

    f.keep = F.keep<D>(i, f.offset);
    f.shaped = N.shaped(alpha1, noise);
    float dyeT = f.shaped * f.keep;
    f.values = VfxParticleLayout.values(i);
    float4 color = F.color<D>(i, f.offset, float2((dyeT - f.shaped) * mat(ColorDissolveInfluence) + f.shaped, 1.0 - f.values.z));
    float mask = C.mask<D>(i, f.offset);
    f.base = vfxHostileTint(vfx::uberRecolor(C.tinted(i, color.xyz, mask), dyeT));
    f.colorAlpha = color.w;
    f.shapeAlpha = N.alphaShape(alpha1, noise);
    f.glow = C.glow(mask, f.shaped);
    return f;
}

// ---- The polar forms: each map read around the quad's centre, on its own tiling.

/// A polar form's point on the quad: its corner, and about the centre its radius (1 at an
/// edge's middle) and its angle in turns.
struct VfxParticlePolar
{
    float2 corner;
    float radius;
    float turns;

    [ForceInline] __init(Interpolants i)
    {
        corner = VfxParticleGBufferLayout.corner(i);
        float x = corner.x * 2.0 - 1.0;
        float y = corner.y * 2.0 - 1.0;
        radius = sqrt(x * x + y * y);
        turns = angleTurns(y, x);
    }

    /// A map's polar point: the corner off the map's UV pair @p pair, plus the radius by
    /// @p tiling.x (its V Tiling) and the turns by @p tiling.y (its U Tiling), moved by the
    /// distortion's @p offset by @p strength. @p turnsFirst: the turns are added before the
    /// offset (the `_polar` normal's order).
    float2 at<D : IVfxParticleDistortion>(float2 pair, float2 tiling, float2 offset, float strength, bool turnsFirst)
    {
        float2 from = corner - pair;
        float y = turnsFirst ? from.y + turns * tiling.y : from.y;
        float2 moved = D.move(float2(from.x + radius * tiling.x, y), offset, strength);
        return float2(moved.x, turnsFirst ? moved.y : moved.y + turns * tiling.y);
    }
};

/// A map read at UV @p uv with the gradients of the polar point @p p, its turns folded
/// seamless.
float4 vfxPolarReadAt(Texture2D<float4> map, SamplerState mapSampler, float2 p, float2 uv)
{
    float2 g = float2(p.x, seamlessTurns(p.y));
    return map.SampleGrad(mapSampler, uv, ddxCoarse(g), ddyCoarse(g));
}

/// A map read at the polar point @p p: the turns (flipped) along U, the radius along V.
float4 vfxPolarRead(Texture2D<float4> map, SamplerState mapSampler, float2 p)
{
    return vfxPolarReadAt(map, mapSampler, p, float2(frac(1.0 - p.y), frac(p.x)));
}

/// The polar forms' distortion (`105`): the map at its polar point.
public struct VfxParticleDistortionPolar : IVfxParticleDistortion
{
    public static float2 offset(Interpolants i)
    {
        VfxParticlePolar p = VfxParticlePolar(i);
        float2 at = p.at<VfxParticleDistortionOff>(vfxParticlePair(i, D4_VFX_PAIR_distortion),
                                                   float2(mat(DistortionMap1VTiling), mat(DistortionMap1UTiling)),
                                                   float2(0.0, 0.0), 0.0, false);
        float2 mapped = toSigned(vfxPolarRead(vfx::distortionMap1, vfxNoiseSampler, at).xy);
        float strength = VfxParticleLayout.values(i).y;
        return float2((mat(UVDistortion1UStrength) * strength) * mapped.x, (mat(UVDistortion1VStrength) * strength) * mapped.y);
    }
    public static float2 move(float2 uv, float2 offset, float strength) { return VfxParticleDistortionMapped.move(uv, offset, strength); }
};

/// A polar form's noise map at its polar point.
float vfxParticlePolarNoise<D : IVfxParticleDistortion>(Interpolants i, float2 offset, Texture2D<float4> map,
                                                        SamplerState mapSampler, int pair, float2 tiling, float strength)
{
    VfxParticlePolar p = VfxParticlePolar(i);
    return vfxPolarRead(map, mapSampler, p.at<D>(vfxParticlePair(i, pair), tiling, offset, strength, false)).x;
}

/// The polar forms' noise 1 (`97`) without its inverse, alpha 1 plainly under it. Alone it
/// is read with the shape's sampler, as the permutations bind it.
public struct VfxParticlePolarNoiseOne : IVfxParticleNoise
{
    public static float2 sample<D : IVfxParticleDistortion>(Interpolants i, float2 offset)
    {
        return float2(vfxParticlePolarNoise<D>(i, offset, vfx::noiseMap1, vfxShapeSampler, D4_VFX_PAIR_noise1,
                                               float2(mat(Noise1VTiling), mat(Noise1UTiling)), mat(UVDistortionNoise1Strength)),
                      0.0);
    }
    public static float shaped(float alpha1, float2 noise) { return saturate((alpha1 * noise.x) * mat(AlphaShapeNoiseMultiplier)); }
    public static float alphaShape(float alpha1, float2 noise) { return VfxParticleNoiseOne.alphaShape(alpha1, noise); }
};

/// ... and with noise 2 (`98`), both blended by Noise Uber Blend Mode.
public struct VfxParticlePolarNoiseTwo : IVfxParticleNoise
{
    public static float2 sample<D : IVfxParticleDistortion>(Interpolants i, float2 offset)
    {
        return float2(vfxParticlePolarNoise<D>(i, offset, vfx::noiseMap1, vfxNoiseSampler, D4_VFX_PAIR_noise1,
                                               float2(mat(Noise1VTiling), mat(Noise1UTiling)), mat(UVDistortionNoise1Strength)),
                      vfxParticlePolarNoise<D>(i, offset, vfx::noiseMap2, vfxNoiseSampler, D4_VFX_PAIR_noise2,
                                               float2(mat(Noise2VTiling), mat(Noise2UTiling)), mat(UVDistortionNoise2Strength)));
    }
    public static float shaped(float alpha1, float2 noise)
    {
        return saturate((alpha1 * saturate(vfxNoiseBlend(noise.x, noise.y))) * mat(AlphaShapeNoiseMultiplier));
    }
    public static float alphaShape(float alpha1, float2 noise) { return VfxParticleNoiseTwo.alphaShape(alpha1, noise); }
};

/// Alpha 1's UV clamped by Alpha1 U and V Clamped.
float2 vfxParticleAlpha1Clamped(float2 uv)
{
    return float2(matOn(Alpha1UClamped) ? saturate(uv.x) : uv.x, matOn(Alpha1VClamped) ? saturate(uv.y) : uv.y);
}

/// The polar forms: alpha 1 on its pair or (Alpha 1 Use PolarUV) its polar point, clamped,
/// masked toward the centre by PolarUV Center Mask (a 2D sphere mask); the dissolve on either
/// by Use Polar Dissolve; the colour at its polar point (@p PolarColor, `_polar`) or as the
/// uber's.
public struct VfxParticleFormPolar<let PolarColor : bool> : IVfxParticleGBufferForm
{
    public static float alpha1<D : IVfxParticleDistortion>(Interpolants i, float2 offset)
    {
        VfxParticlePolar p = VfxParticlePolar(i);
        float2 pair = vfxParticlePair(i, D4_VFX_PAIR_shape);
        float2 at = vfxParticleAlpha1Clamped(p.at<D>(pair, float2(mat(Alpha1VTiling), mat(Alpha1UTiling)), offset,
                                                     mat(UVDistortionShapeStrength), false));
        float polar = vfxPolarReadAt(vfx::shapeMap, vfxShapeSampler, at, float2(1.0 - at.y, at.x)).x;
        float plain = sampleMap(vfx::shapeMap, vfxParticleAlpha1Clamped(D.move(pair, offset, mat(UVDistortionShapeStrength)))).x;
        float alpha1 = matOn(Alpha1UsePolarUV) ? polar : plain;
        float2 fromCentre = p.corner - 0.5;
        float centre = saturate((sqrt(fromCentre.x * fromCentre.x + fromCentre.y * fromCentre.y) - mat(SphereMask2DRadius)) /
                                (1.0 - mat(SphereMask2DHardness)));
        return (alpha1 * centre - alpha1) * mat(PolarUVCenterMask) + alpha1;
    }
    public static float keep<D : IVfxParticleDistortion>(Interpolants i, float2 offset)
    {
        VfxParticlePolar p = VfxParticlePolar(i);
        float2 pair = vfxParticlePair(i, D4_VFX_PAIR_dissolve);
        float2 at = p.at<D>(pair, float2(mat(DissolveMaskVTiling), mat(DissolveMaskUTiling)), offset,
                            mat(UVDistortionDissolveStrength), false);
        float polar = vfxPolarRead(vfx::dissolveMap, vfxShapeSampler, at).x;
        float plain = sampleMapWith(vfx::dissolveMap, vfxNoiseSampler, D.move(pair, offset, mat(UVDistortionDissolveStrength))).x;
        return vfx::uberDissolve(VfxParticleGBufferLayout.dissolveAmount(i), matOn(UsePolarDissolve) ? polar : plain);
    }
    public static float4 color<D : IVfxParticleDistortion>(Interpolants i, float2 offset, float2 gradient)
    {
        if (!PolarColor)
            return VfxParticleFormUber<VfxParticleShapePlain>.color<D>(i, offset, gradient);
        VfxParticlePolar p = VfxParticlePolar(i);
        float2 at = p.at<D>(vfxParticlePair(i, D4_VFX_PAIR_color), float2(mat(Color1VTiling), mat(Color1UTiling)), offset,
                            mat(UVDistortionShapeStrength), false);
        float2 uv = mat(ZSwitchParticleColorMethod) == ColorMethod.Gradient ? vfxGradientClamp(gradient)
                                                                            : float2(frac(1.0 - at.y), frac(at.x));
        return vfxPolarReadAt(vfx::colorMap, vfxShapeSampler, at, uv);
    }
};

// ---- The normal.

/// Where the tangent-space normal is read.
public interface IVfxParticleNormalMap
{
    static float3 read<D : IVfxParticleDistortion>(Interpolants i, float2 offset);
}

/// The uber's: the normal map (`47`) on its UV pair.
public struct VfxParticleNormalUv : IVfxParticleNormalMap
{
    public static float3 read<D : IVfxParticleDistortion>(Interpolants i, float2 offset)
    {
        float2 uv = D.move(vfxParticlePair(i, D4_VFX_PAIR_normal), offset, mat(UVDistortionNormal1Strength));
        return unpackNormal(sampleMap(vfx::normalMap, uv).xy);
    }
};

/// The polar forms': the normal map (`3`) at its polar point; `_polar` adds its turns
/// before the offset (@p TurnsFirst).
public struct VfxParticleNormalPolar<let TurnsFirst : bool> : IVfxParticleNormalMap
{
    public static float3 read<D : IVfxParticleDistortion>(Interpolants i, float2 offset)
    {
        VfxParticlePolar p = VfxParticlePolar(i);
        float2 at = p.at<D>(vfxParticlePair(i, D4_VFX_PAIR_normal), float2(mat(NormalVTiling), mat(NormalUTiling)), offset,
                            mat(UVDistortionNormal1Strength), TurnsFirst);
        return unpackNormal(vfxPolarRead(normal, vfxNoiseSampler, at).xy);
    }
};

/// The normal, and the alpha in the order the normal's form builds it.
public interface IVfxParticleGBufferNormal
{
    /// The alpha from the alpha's shape, the colour's alpha and the dissolve's keep.
    static float alpha(float shapeAlpha, float colorAlpha, float keep);
    /// The view-space normal (unnormalised).
    static float3 normal<D : IVfxParticleDistortion>(Interpolants i, float2 offset, float shapeAlpha, float keep);
}

/// Tangent-space @p n scaled by Normal Intensity about +z, in view space.
float3 vfxParticleGBufferToView(Interpolants i, float3 n)
{
    n = vfx::normalIntensity(n);
    float3 normal = VfxParticleGBufferLayout.viewNormal(i);
    float4 tangent = VfxParticleGBufferLayout.viewTangent(i);
    return mul(n, float3x3(tangent.xyz, cross(normal, tangent.xyz) * tangent.w, normal));
}

public struct VfxParticleNormalMapped<T : IVfxParticleNormalMap> : IVfxParticleGBufferNormal
{
    public static float alpha(float shapeAlpha, float colorAlpha, float keep) { return (shapeAlpha * colorAlpha) * keep; }
    public static float3 normal<D : IVfxParticleDistortion>(Interpolants i, float2 offset, float shapeAlpha, float keep)
    {
        return vfxParticleGBufferToView(i, T.read<D>(i, offset));
    }
};

/// `_dissolveNormal`: the map flattened toward the dissolving edge (VfxNormalDissolve) by the
/// alpha before the colour's.
public struct VfxParticleNormalDissolved<T : IVfxParticleNormalMap> : IVfxParticleGBufferNormal
{
    public static float alpha(float shapeAlpha, float colorAlpha, float keep) { return (keep * shapeAlpha) * colorAlpha; }
    public static float3 normal<D : IVfxParticleDistortion>(Interpolants i, float2 offset, float shapeAlpha, float keep)
    {
        return vfxParticleGBufferToView(i, VfxNormalDissolve.normal(T.read<D>(i, offset), keep * shapeAlpha));
    }
};

// ---- Roughness, metal and the swipe.

/// Where the roughness and metal come from.
public interface IVfxParticleGBufferPbr
{
    static float roughness(Interpolants i);
    static float metal(Interpolants i);
}

public struct VfxParticlePbrConstant : IVfxParticleGBufferPbr
{
    public static float roughness(Interpolants i) { return mat(Roughness); }
    public static float metal(Interpolants i) { return 0.0; }
};

/// The roughness and metal maps (`62`, `63`).
float vfxParticleRoughnessMap(Interpolants i) { return sampleMap(roughness, vfxParticlePair(i, D4_VFX_PAIR_roughness)).x; }
float vfxParticleMetalMap(Interpolants i) { return sampleMap(metal, vfxParticlePair(i, D4_VFX_PAIR_metal)).x; }

/// `_pbrTex`: the roughness map.
public struct VfxParticlePbrRoughness : IVfxParticleGBufferPbr
{
    public static float roughness(Interpolants i) { return vfxParticleRoughnessMap(i); }
    public static float metal(Interpolants i) { return 0.0; }
};

/// `_noUVDist_pbrTex`: the roughness and metal maps.
public struct VfxParticlePbrMaps : IVfxParticleGBufferPbr
{
    public static float roughness(Interpolants i) { return vfxParticleRoughnessMap(i); }
    public static float metal(Interpolants i) { return vfxParticleMetalMap(i); }
};

/// What scales the alpha last.
public interface IVfxParticleGBufferSwipe
{
    static float alpha(Interpolants i, float alpha);
}

public struct VfxParticleSwipeNone : IVfxParticleGBufferSwipe
{
    public static float alpha(Interpolants i, float alpha) { return alpha; }
};

/// `_alphaSwipe`: the swipe map (`16`) offset by the vertex's swipe (values' y, -1..1),
/// smoothstepped between Alpha Swipe Falloff Min and Max.
public struct VfxParticleSwipeMapped : IVfxParticleGBufferSwipe
{
    public static float alpha(Interpolants i, float alpha)
    {
        float swipe = saturate(toSigned(VfxParticleLayout.values(i).y) + sampleMap(vfx::alphaSwipeMap, vfxParticlePair(i, D4_VFX_PAIR_swipe)).x);
        float t = saturate((swipe - mat(AlphaSwipeFalloffMin)) / (mat(AlphaSwipeFalloffMax) - mat(AlphaSwipeFalloffMin)));
        return alpha * saturate(smoothCurve(t));
    }
};

// ---- The graphs.

/// The G-buffer particle: the front's alpha by brightness, the exposure and a threshold for
/// the template's test; Helltide's water over the albedo and roughness, and the glow.
public struct VfxParticleGBuffer<F : IVfxParticleGBufferForm, D : IVfxParticleDistortion, N : IVfxParticleNoise,
                                 C : IVfxParticleGBufferColor, M : IVfxParticleGBufferNormal, P : IVfxParticleGBufferPbr,
                                 W : IVfxParticleGBufferSwipe>
    : IVfxParticleGBufferGraph
{
    public static Surface evaluate(Interpolants i)
    {
        VfxParticleGBufferFront f = vfxParticleGBufferFront<F, D, N, C>(i);
        float alpha = W.alpha(i, M.alpha(f.shapeAlpha, f.colorAlpha, f.keep));

        float exposure = viewExposure();
        float faded = saturate(mat(AlphaBrightnessGlobal) * alpha) * i.color0().w;
        faded = matOn(UseAlphaSoftFadeOutDistance) ? 0.0 : faded;
        faded = forward::thresholded(saturate(faded * forward::exposureAlpha(exposure)));
        float glow = (f.glow * f.values.x) * mat(EmissiveMultiplier);
        float emission = matOn(ExposureCompensationEnabled) ? glow / exposure : glow;

        float wet = vfxWet();
        bool water = matOn(RecolorForHelltideWater);
        float3 sea = scene::helltideWaterColor();
        Surface s;
        s.albedo = water ? ((sea - f.base) + (sea * vfx::kWaterDarken) * alpha) * wet + f.base : f.base;
        s.roughness = water ? wet * (vfx::kWaterRoughness - alpha) + alpha : P.roughness(i);
        s.metal = P.metal(i);
        s.ao = 1.0;
        s.normal = M.normal<D>(i, f.offset, f.shapeAlpha, f.keep);
        s.emission = emission * mat(RemotePlayerAlphaFadeValue);
        s.coverage = 1.0;
        s.alpha = faded * mat(RemotePlayerAlphaFadeValue);
        return s;
    }
};

/// The dithered particles' test: their alpha is 0 or 1, kept above a half.
public struct VfxParticleAlphaTestHalf : IAlphaTest
{
    public static void apply(float alpha) { portableClip(alpha > 0.5 ? 1.0 : -1.0); }
};

/// `vfx_particle_gBuffer_uber_lit_dithered`: alpha 1 and the alpha dithered against the
/// pixel's threshold, as is the vertex alpha; the vertex's normal, a whole roughness, and
/// Helltide's water plainly.
public struct VfxParticleGBufferDithered<D : IVfxParticleDistortion, N : IVfxParticleNoise> : IVfxParticleGBufferGraph
{
    public static Surface evaluate(Interpolants i)
    {
        VfxParticleGBufferFront f =
            vfxParticleGBufferFront<VfxParticleFormUber<VfxParticleShapeDithered>, D, N, VfxParticleColorPlain>(i);
        float threshold = ditherThreshold(i.position().xy);
        float covered = f.keep * f.shapeAlpha >= threshold ? 1.0 : 0.0;
        float alpha = saturate((covered * f.colorAlpha) * mat(AlphaBrightnessGlobal));
        // The vertex alpha, and a whole fade [inferred], against the same threshold.
        alpha = ((i.color0().w >= threshold ? 1.0 : 0.0) * alpha) * (1.0 >= threshold ? 1.0 : 0.0);

        float exposure = viewExposure();
        float glow = (f.glow * f.values.x) * mat(EmissiveMultiplier);
        float emission = matOn(ExposureCompensationEnabled) ? glow / exposure : glow;

        Surface s;
        s.albedo = vfxWaterAlbedo(f.base);
        s.roughness = 1.0;
        s.metal = 0.0;
        s.ao = 1.0;
        s.normal = VfxParticleGBufferLayout.viewNormal(i);
        s.emission = emission * mat(RemotePlayerAlphaFadeValue);
        s.coverage = 1.0;
        s.alpha = alpha;
        return s;
    }
};
