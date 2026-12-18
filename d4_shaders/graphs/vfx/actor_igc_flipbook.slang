// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The cinematics' motion-vector flipbook (V5 round 3, fork G): `IGC_vfx_flipbookAtlas_mv_6d`.
// Each frame of the atlas is pushed toward the other along its motion vectors before the two
// blend by the actor's clock; its alpha, colour, emissive levels and two normal maps are read
// so; tinted and faded from night to day; lit as fork T's rough dielectric with no shadow map
// (nodes/vfx/pixel_lighting_rough_clear.slang). Root: roots/vfx/particle_ps.slang.

#include "prelude.slangh"

/// Where the flipbook keeps this frame's UV, the step to the next frame's, and the vertex's
/// alpha.
public struct VfxIgcFlipbookLayout
{
    [ForceInline] public static float2 frameUv(Interpolants i) { return i.texcoord8().xy; }
    [ForceInline] public static float2 frameStep(Interpolants i) { return i.texcoord7().xy; }
    /// [inferred: the particle system's alpha, by Alpha Brightness Global]
    [ForceInline] public static float alpha(Interpolants i) { return i.texcoord3().x; }
};

namespace diablo4::igcflipbook
{
/// How far a motion vector carries a frame at IGC Flipbook Mv Distortion Mult 1.
static const float kMotionScale = 0.1;
/// The power the emissive levels are raised to before Emissive Multiplier.
static const float kGlowPower = 0.6;

/// The motion vector at @p uv: red and green from 0..1 to -1..1, green flipped.
float2 motion(float2 uv)
{
    float2 texel = sampleMap(vfx::flipbookMotionMap, uv).xy;
    return float2(texel.x * 2.0 - 1.0, (1.0 - texel.y) * 2.0 - 1.0);
}

/// The two frames' UVs, each pushed toward the other, and how far the blend has gone.
struct Frames
{
    float2 next;
    float2 now;
    float blend;

    /// @p map's two frames, blended.
    float4 read(Texture2D<float4> map)
    {
        float4 a = sampleMap(map, next), b = sampleMap(map, now);
        return (a - b) * blend + b;
    }

    /// @p map's two frames as normals, blended.
    float3 normal(Texture2D<float4> map)
    {
        float3 a = unpackNormal(sampleMap(map, next).xy), b = unpackNormal(sampleMap(map, now).xy);
        return (a - b) * blend + b;
    }
};

/// The frames at the vertex's UVs: the next pushed along its motion by what is left of the
/// blend, this one back along its own by the blend.
Frames frames(Interpolants i)
{
    Frames f;
    f.blend = frac(actor::flipbookFrame());
    float2 now = VfxIgcFlipbookLayout.frameUv(i);
    float2 next = VfxIgcFlipbookLayout.frameStep(i) + now;
    float strength = mat(IGCFlipbookMvDistortionMult) * kMotionScale;
    float2 toNext = motion(next), fromNow = motion(now);
    f.next = (toNext * (1.0 - f.blend)) * strength + next;
    // The game's fast math took v's product apart from u's.
    f.now = now - float2((fromNow.x * f.blend) * strength, (strength * f.blend) * fromNow.y);
    return f;
}

/// The emissive mask @p mask through Levels Min, Max and Gamma.
float levels(float mask)
{
    float range = min(max(mask - mat(LevelsMin), 0.0) / (mat(LevelsMax) - mat(LevelsMin)), 1.0);
    return powExp2(range, 1.0 / mat(LevelsGamma));
}

/// The detail normal (`212`) laid over the normal map's (`47`), the blend's xy by IGC Global
/// Normal Intensity.
float3 blendedNormal(Frames f)
{
    float3 detail = f.normal(detailNormalMap1);
    float3 base = f.normal(vfx::normalMap);
    float3 b = float3(base.xy * detail.z + base.z * detail.xy, base.z * detail.z);
    float r = rsqrt(dot(b, b));
    float intensity = mat(IGCGlobalNormalIntensity);
    return float3((intensity * b.x) * r, (intensity * b.y) * r, (r * b.z - 1.0) * intensity + 1.0);
}
} // namespace diablo4::igcflipbook

/// `IGC_vfx_flipbookAtlas_mv_6d`: the frames' alpha by the vertex's, soft where it meets the
/// scene, faded out over its own distance where asked, kept by the exposure and the threshold,
/// then by the night-to-day alpha; their colour by the night-to-day tint, glowing by the
/// emissive mask's levels; two sided.
public struct VfxActorIgcFlipbook : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        igcflipbook::Frames f = igcflipbook::frames(i);
        float3 P = i.viewPosition();
        float gap = forward::depthGap(P.z, i.position().xy);
        float exposure = viewExposure();

        float alpha = saturate((mat(AlphaBrightnessGlobal) * VfxIgcFlipbookLayout.alpha(i)) * f.read(vfx::flipbookAlphaMap).x);
        alpha = (alpha * i.color0().w) * forward::softFade(gap, mat(AlphaSoftDistance));
        alpha = matOn(UseAlphaSoftFadeOutDistance) ? alpha * (1.0 - forward::softFade(gap, mat(AlphaSoftFadeOutDistance))) : alpha;
        alpha = forward::thresholded(saturate(alpha * forward::exposureAlpha(exposure))) * mat(RemotePlayerAlphaFadeValue);
        alpha = alpha * lerp(mat(IGCToDNightAlphaMultipler), mat(IGCToDDayAlphaMultipler), scene::daylight());

        float3 tint = lerp(mat(IGCToDNightColorGlobalTint).xyz, mat(IGCToDDayColorGlobalTint).xyz, scene::daylight());
        float3 albedo = saturate(tint * f.read(vfx::flipbookColorMap).xyz);
        float glow = powExp2(igcflipbook::levels(f.read(emissiveMaskMap).x), igcflipbook::kGlowPower) * mat(EmissiveMultiplier);

        float3 N = normalize(tangentToView(igcflipbook::blendedNormal(f), i));
        N = i.isFrontFace() ? N : -N;
        pixellight::Pixel px = pixellight::pixel(P, N, normalize(-P), albedo, 0.0, 1.0);
        float epsilon = actor::effectSoftFalloff() > 0.0 ? vertexlight::kSoftFalloffEpsilon : vertexlight::kFalloffEpsilon;
        float3 lit = roughlight::shadeClear(px, albedo, albedo * glow, passSampler3, epsilon);
        // The fog volumes' far depth shares the exposure's sampler.
        return float4(forward::foggedVolumes(lit, P, i.fog().x, VfxForwardLayout.fogDensity(i), i.position().xy, passSampler1,
                                             exposureSampler),
                      alpha);
    }
};
