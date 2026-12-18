// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The VFX uber's other unlit forward trails (V5 round 2, fork T): `_noDOF`, the unlit trail
// (graphs/vfx/trail.slang) whose glow takes the emissive mask, and `_flipbookVerticalScroll`,
// whose shape steps through a flipbook and whose distortion grows over each frame. Their root
// is roots/vfx/particle_ps.slang.

#include "prelude.slangh"

__include "graphs/vfx/actor";
__include "graphs/vfx/trail_lit";

namespace diablo4::vfx
{
/// The flipbook's time, in frames: Flipbook Speed by the scene's time, plus its random time
/// range by a wave of the time at Flipbook Speed Variance Sin Speed.
public float flipbookTime()
{
    float wave = sin(mat(FlipbookSpeedVarianceSinSpeed) * scene::time()) * 0.5 + 0.5;
    return mat(FlipbookSpeedVarianceRandomTimeRange) * wave + mat(FlipbookSpeed) * scene::time();
}
} // namespace diablo4::vfx

/// The flipbook trail's start [inferred: a random 0..1 of the trail's, beside its values].
public struct VfxFlipbookLayout
{
    [ForceInline] public static float random(Interpolants i) { return i.texcoord7().w; }
};

/// The flipbook trail's UV distortion: the map's offset by the U and V strengths, grown with
/// the vertex's strength (doubled) over each flipbook frame.
public struct VfxRopeDistortionFlipbook : IVfxRopeDistortion
{
    public static float2 offset(Interpolants i)
    {
        float2 uv = vfxRopeUv(i, mat(PerMeterUVUVDistortion1), D4_VFX_PAIR_distortionPM, D4_VFX_PAIR_distortion);
        float2 mapped = toSigned(sampleMapWith(vfx::distortionMap1, vfxNoiseSampler, uv).xy);
        float t = vfx::flipbookTime();
        float strength = (VfxRopeLayout.values(i).y * 2.0) * min(t - floor(t), 1.0);
        return float2((mat(UVDistortion1UStrength) * mapped.x) * strength, (mapped.y * mat(UVDistortion1VStrength)) * strength);
    }
    public static float2 move(float2 uv, float2 offset, float strength) { return uv + offset * strength; }
    public static float2 moveFused(float2 uv, float2 offset, float strength) { return mad(offset, strength, uv); }
};

/// The trail's shape (alpha 1) and how the noise shapes it: on its UV set, moved by the
/// distortion and clipped where empty; or (`_flipbookVerticalScroll`) a frame of a flipbook
/// along U, unclipped.
public interface IVfxTrailShape
{
    static float shape<D : IVfxRopeDistortion>(Interpolants i, float2 offset);
    /// The shape by the noise and Alpha Shape Noise Multiplier, before its clamp.
    static float shaped(float shape, float noise);
}

public struct VfxTrailShapeMoved : IVfxTrailShape
{
    public static float shape<D : IVfxRopeDistortion>(Interpolants i, float2 offset)
    {
        float2 uv = vfxRopeUv(i, mat(PerMeterUVAlpha1), D4_VFX_PAIR_shapePM, D4_VFX_PAIR_shape);
        uv = D.moveFused(uv, offset, mat(UVDistortionShapeStrength));
        float value = matOn(PerMeterUVAlpha1) ? sampleMapWith(vfx::shapeMap, d4Sampler0, uv).x :
                                                sampleMapWith(vfx::shapeMap, rampSampler, uv).x;
        portableClip(value - kShapeCutoff);
        return value;
    }
    public static float shaped(float shape, float noise) { return (shape * noise) * mat(AlphaShapeNoiseMultiplier); }
};

public struct VfxTrailShapeFlipbook : IVfxTrailShape
{
    public static float shape<D : IVfxRopeDistortion>(Interpolants i, float2 offset)
    {
        float t = vfx::flipbookTime();
        float frame = 1.0 / mat(FlipbookCount);
        float start = matOn(UseRandomFlipbookStart) ? floor(mat(FlipbookCount) * VfxFlipbookLayout.random(i)) : 0.0;
        float2 uv = vfxRopeUv(i, mat(PerMeterUVAlpha1), D4_VFX_PAIR_shapePM, D4_VFX_PAIR_shape);
        uv = float2(((uv.x + floor(t)) + mat(UVDistortionShapeStrength) * offset.x) * frame + start,
                    (frame * offset.y) * mat(UVDistortionShapeStrength) + uv.y);
        return sampleMap(vfx::shapeMap, uv).x;
    }
    public static float shaped(float shape, float noise) { return (mat(AlphaShapeNoiseMultiplier) * noise) * shape; }
};

/// The forward trail with its glow from @p M (IVfxTrailMaps.glow: the vertex's alone, or
/// (`_noDOF`) the emissive mask's by it) and its shape from @p S.
public struct VfxTrailFormForward<N : IVfxNoise, D : IVfxRopeDistortion, C : IVfxRopeColor, M : IVfxTrailMaps,
                                  S : IVfxTrailShape> : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        float2 offset = D.offset(i);
        float2 dissolveUv = vfxRopeUv(i, mat(PerMeterUVDissolveMask), D4_VFX_PAIR_dissolvePM, D4_VFX_PAIR_dissolve);
        float dissolveMap = sampleMapWith(vfx::dissolveMap, vfxNoiseSampler,
                                          D.move(dissolveUv, offset, mat(UVDistortionDissolveStrength))).x;
        float2 noise1Uv = vfxRopeUv(i, mat(PerMeterUVNoise1), D4_VFX_PAIR_noise1PM, D4_VFX_PAIR_noise1);
        float noise1 = sampleMapWith(vfx::noiseMap1, vfxNoiseSampler, D.move(noise1Uv, offset, mat(UVDistortionNoise1Strength))).x;
        float2 noise2Uv = vfxRopeUv(i, mat(PerMeterUVNoise2), D4_VFX_PAIR_noise2PM, D4_VFX_PAIR_noise2);
        float noise2 = N.sample(D.move(noise2Uv, offset, mat(UVDistortionNoise2Strength)));
        float shape = S.shape<D>(i, offset);

        float facing = vfxRopeFacing(i);
        float colorFresnel = vfxRopeFresnel(facing, mat(FresnelPowerColor), mat(FresnelSlopeColor), mat(FresnelInverseColor));
        float dissolve = vfx::uberDissolve(forward::uberDissolveAmount(VfxLayout.dissolveAmount(i), gap), dissolveMap);
        float shaped = saturate(S.shaped(shape, N.shape(noise1, noise2)));
        float3 color = C.color<D>(i, offset, colorFresnel, shaped, dissolve);
        float3 base = vfxHostileTint(vfx::uberRecolor(color, shaped * dissolve));

        float white1 = towardOne(noise1, mat(Noise1AlphaLerpToWhite));
        float white2 = towardOne(noise2, mat(Noise2AlphaLerpToWhite));
        float shapedAlpha = saturate((mat(AlphaShapeNoiseMultiplier) * shape) * N.alpha(white1, white2)) * dissolve;
        float alpha = shapedAlpha * vfxRopeFresnel(facing, mat(FresnelPower), mat(FresnelSlope), mat(FresnelInverse));
        float exposure = viewExposure();
        alpha = saturate((alpha * forward::exposureAlpha(exposure)) * forward::softFade(gap, mat(AlphaSoftDistance)));
        alpha = forward::thresholded(saturate(alpha * mat(AlphaBrightnessGlobal)) * i.color0().w);

        float3 rgb = base / exposure;
        float glow = M.glow<D>(i, offset) * mat(RemotePlayerAlphaFadeValue);
        float3 lit = ((rgb * glow) * scene::emissionScale()) + rgb;
        return float4(forward::fogged(lit, i.fog().x, VfxForwardLayout.fogDensity(i), i.viewPosition()),
                      alpha * mat(RemotePlayerAlphaFadeValue));
    }
};
