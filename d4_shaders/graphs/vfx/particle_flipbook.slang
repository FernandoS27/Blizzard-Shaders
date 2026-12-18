// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The flipbook particles (V5 round 2, fork U): `particle_blend_flipbookBlend_unlit` with its
// `_noAA` and `_noDOF` forms, `_lit` and `_unlit_alphaSoftErode`, the lit variants' particle
// (graphs/vfx/particle_variants.slang) whose shape blends one frame of a flipbook into the next,
// with no cut; and `DEPRECATED_particle_blend_flipbook_lit`, a sheet's frame thrown about by the
// distortion map. Root: roots/vfx/particle_ps.slang.

#include "prelude.slangh"

__include "graphs/vfx/particle_variants";

// The UV pairs are packed from TEXCOORD7 as the forward particle's, the shape's on the record's
// frame; the frames, the shape's UV in the next frame and the values follow them
// (D4_VFX_FRESNEL - 3, - 2, - 1).

/// Where the flipbook keeps what its vertex program adds after the UV pairs.
public struct VfxParticleFlipbookLayout
{
    /// How far the record's frame (TEXCOORD12.x) has gone toward the next: its fraction.
    [ForceInline] public static float blend(Interpolants i) { return frac(i.texcoord(D4_VFX_FRESNEL - 3).x); }
    /// The shape's UV in the next frame (particle::nextFrameUv).
    [ForceInline] public static float2 nextShapeUv(Interpolants i) { return i.texcoord(D4_VFX_FRESNEL - 2).xy; }
};

/// The flipbooks' distortion (`105`): the map's offset by U and V strengths alone, no vertex
/// strength.
public struct VfxParticleDistortionUnscaled : IVfxParticleDistortion
{
    public static float2 offset(Interpolants i)
    {
        float2 mapped = toSigned(sampleMapWith(vfx::distortionMap1, vfxNoiseSampler, vfxParticlePair(i, D4_VFX_PAIR_distortion)).xy);
        return float2(mapped.x * mat(UVDistortion1UStrength), mapped.y * mat(UVDistortion1VStrength));
    }
    public static float2 move(float2 uv, float2 offset, float strength) { return offset * strength + uv; }
};

/// The flipbook's shape: its frame (the shape's pair) toward the next by the blend, both moved
/// by the distortion over a frame's span (draw::flipbookFrameSize).
float vfxParticleFlipbookShape<D : IVfxParticleDistortion>(Interpolants i, float2 offset)
{
    float2 frameOffset = offset * draw::flipbookFrameSize();
    float strength = mat(UVDistortionShapeStrength);
    float next = sampleMapWith(vfx::shapeMap, vfxShapeSampler, D.move(VfxParticleFlipbookLayout.nextShapeUv(i), frameOffset, strength)).x;
    float now = sampleMapWith(vfx::shapeMap, vfxShapeSampler, D.move(vfxParticlePair(i, D4_VFX_PAIR_shape), frameOffset, strength)).x;
    return (next - now) * VfxParticleFlipbookLayout.blend(i) + now;
}

/// What `_alphaSoftErode` changes: an erosion that eats the alpha where the particle meets the
/// scene, its thin parts first; the dye's point and the alpha under it, and a tail with no soft
/// edge, fade out, threshold or remote player's fade on the alpha.
public interface IVfxParticleErosion
{
    /// The dye's point from the dyed alpha @p dyeT at depth gap @p gap.
    static float dyed(float dyeT, float gap);
    /// The alpha from the shape under the noise @p alphaShape, the colour's @p colorAlpha and the
    /// dissolve's @p keep.
    static float alpha(float alphaShape, float colorAlpha, float keep, float gap);
    /// The colour @p base lit by S, under the alpha @p alpha.
    static float4 tail<S : IVfxParticleShade>(Interpolants i, float3 base, float alpha, float gap);
}

public struct VfxParticleErosionNone : IVfxParticleErosion
{
    public static float dyed(float dyeT, float gap) { return dyeT; }
    public static float alpha(float alphaShape, float colorAlpha, float keep, float gap) { return (alphaShape * colorAlpha) * keep; }
    public static float4 tail<S : IVfxParticleShade>(Interpolants i, float3 base, float alpha, float gap)
    {
        return vfxParticleForwardTail<S>(i, base, alpha, gap);
    }
};

/// What the erosion keeps of @p value at depth gap @p gap: all from Alpha Soft Distance on, and
/// nearer the scene only what Depth Fade Power leaves of it.
float vfxParticleEroded(float value, float gap)
{
    return saturate((forward::softFade(gap, mat(AlphaSoftDistance)) * 2.0 - 1.0) + saturate(powExp2(value, mat(DepthFadePower))));
}

/// The alpha @p alpha by brightness and the vertex's, under the exposure's alpha, with none of
/// the forward tail's soft edges, threshold or remote player's fade (`_alphaSoftErode`, the
/// low-health screen).
float vfxParticleExposedAlpha(Interpolants i, float alpha, float exposure)
{
    return saturate((saturate(mat(AlphaBrightnessGlobal) * alpha) * i.color0().w) * forward::exposureAlpha(exposure));
}

public struct VfxParticleErosionSoft : IVfxParticleErosion
{
    public static float dyed(float dyeT, float gap) { return vfxParticleEroded(dyeT, gap) * dyeT; }
    public static float alpha(float alphaShape, float colorAlpha, float keep, float gap)
    {
        float kept = keep * alphaShape;
        return (kept * colorAlpha) * vfxParticleEroded(kept, gap);
    }
    public static float4 tail<S : IVfxParticleShade>(Interpolants i, float3 base, float alpha, float gap)
    {
        float exposure = viewExposure();
        return float4(S.shade(i, base, alpha, exposure), vfxParticleExposedAlpha(i, alpha, exposure));
    }
};

/// The flipbook particle: the lit variants' particle with the flipbook's shape, the uber's
/// dissolve and colour, the erosion E and the light S.
public struct VfxParticleFlipbookForward<D : IVfxParticleDistortion, N : IVfxParticleNoise, X : IVfxParticleDissolve,
                                         E : IVfxParticleErosion, S : IVfxParticleShade> : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        float2 offset = D.offset(i);
        float2 noise = N.sample<D>(i, offset);
        float alpha1 = vfxParticleFlipbookShape<D>(i, offset);

        float keep = X.keep<D>(i, offset, gap);
        float shaped = N.shaped(alpha1, noise);
        float dyeT = E.dyed(shaped * keep, gap);
        float2 mapUv = D.move(vfxParticlePair(i, D4_VFX_PAIR_color), offset, mat(UVDistortionShapeStrength));
        float4 color = sampleMapWith(vfx::colorMap, vfxNoiseSampler,
                                     vfx::uberColorUv(X.gradientU(shaped, dyeT), VfxParticleLayout.values(i).z, mapUv));
        float3 base = vfx::uberFinish(i, color.xyz, dyeT);
        return E.tail<S>(i, base, E.alpha(N.alphaShape(alpha1, noise), color.w, keep, gap), gap);
    }
};

/// Where `DEPRECATED_particle_blend_flipbook_lit` keeps what the forward particle's layout does
/// not name.
public struct VfxParticleOldFlipbookLayout
{
    /// A random 0..1 of the particle's [inferred] (the values' w): it flips the frame and starts
    /// the flipbook.
    [ForceInline] public static float random(Interpolants i) { return i.texcoord(D4_VFX_FRESNEL - 1).w; }
    /// How far through its life the particle is [inferred] (the record's COLOR1.w).
    [ForceInline] public static float age(Interpolants i) { return i.color1().w; }
};

/// @p t (0..1) turned over to 1 - @p t where the random @p chance is above a half.
float vfxParticleRandomFlip(float t, float chance) { return (t - (1.0 - t)) * (chance > 0.5 ? 0.0 : 1.0) + (1.0 - t); }

/// `DEPRECATED_particle_blend_flipbook_lit`: a frame of a sheet of Flipbook Count along U (by
/// the particle's age, Flipbook Loop Count times over its life, from a random frame where Use
/// Random Flipbook Start), turned over at random where Allow U and V Flip; thrown about by the
/// distortion map (`105`, about its centre, by the vertex's strength) and cut where the
/// vertex's alpha is under the mask. Raised to Alpha Power by Alpha Scalar, it reads its colour
/// along the effect's gradient (`89`); the dye ramp's first colour; lit by S.
public struct VfxParticleOldFlipbookForward<S : IVfxParticleShade> : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        float random = VfxParticleOldFlipbookLayout.random(i);
        float firstChance = hash(random);
        float2 pair = vfxParticlePair(i, D4_VFX_PAIR_shape);
        float u = matOn(AllowUFlip) ? vfxParticleRandomFlip(pair.x, firstChance) : pair.x;
        float v = matOn(AllowVFlip) ? vfxParticleRandomFlip(pair.y, hash(firstChance)) : pair.y;
        float count = mat(FlipbookCount);
        float played = floor((mat(FlipbookLoopCount) * VfxParticleOldFlipbookLayout.age(i)) * count);
        float frame = matOn(UseRandomFlipbookStart) ? played + floor(count * random) : played;

        float3 values = VfxParticleLayout.values(i);
        float2 thrown = (sampleMapWith(vfx::distortionMap1, vfxNoiseSampler, vfxParticlePair(i, D4_VFX_PAIR_distortion)).xy -
                         0.5) * values.y + 0.5;
        float mask = sampleMap(vfx::flipbookCutMask, vfxParticlePair(i, D4_VFX_PAIR_mask)).x;
        float kept = i.color0().w - mask >= 0.0 ? 1.0 : 0.0;
        float2 sheetUv = float2(((frame + u) / count - 1.0) + thrown.x * 2.0, (v - 1.0) + thrown.y * 2.0);
        float value = sampleMap(vfx::flipbookSheet, sheetUv).x * kept;
        float along = saturate(powExp2(value, mat(AlphaPower)) * mat(AlphaScalar));
        float4 color = sampleMapWith(vfx::gradientMap, gradientSampler, float2(along, 1.0 - values.z));
        float3 base = vfxHostileTint(vfx::uberRecolorFirstDye((mat(ColorGlobalTint).xyz * i.color0().xyz) * color.xyz));
        return vfxParticleForwardTail<S>(i, base, saturate(value), gap);
    }
};
