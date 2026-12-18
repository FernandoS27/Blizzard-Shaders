// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The player proximity barriers (V5 round 3, fork U): `vfx_actor_playerProximityBarrier` and
// `vfx_actor_playerProximityBubbleBarrier`. The unlit uber on a skinned actor's values, its
// noises, dissolve and distortion read on the first UV set tiled by the object's whole scale; as
// a player nears (the pixel, or the object), the noises give way to white, the colour's by
// Player Proximity Color Power and the alpha's by Player Proximity Alpha Power. The noises join
// by their greater. The UV pairs are packed from TEXCOORD8 (D4_VFX_PAIR_<role>), the vertex
// fresnel after them (D4_VFX_FRESNEL). Root: roots/vfx/particle_ps.slang.

#include "prelude.slangh"

// The distortion's and the dissolve's CBMatTex rows (the noises' are 0 and 4).
#ifndef D4_MATTEX_BARRIER_DISTORTION
#define D4_MATTEX_BARRIER_DISTORTION 12
#endif
#ifndef D4_MATTEX_BARRIER_DISSOLVE
#define D4_MATTEX_BARRIER_DISSOLVE 28
#endif

/// The barrier's own interpolant: the mesh's first UV set as it is.
struct VfxBarrierLayout
{
    [ForceInline] static float2 uv0(Interpolants i) { return i.texcoord7().xy; }
};

namespace diablo4::barrier
{
/// The noises' CBMatTex rows.
static const uint kNoise1Row = 0;
static const uint kNoise2Row = 4;
/// The tiles are turned about their centre by no angle: its sine, -0 as the game's, kept so a
/// scale that is not finite reads as it does there.
static const float kTileTurnSine = -0.0;
/// The second player is measured from a meter above its position [inferred].
static const float kSecondPlayerRaise = 1.0;
/// The bubble's soft ramp is read inside 0.01..0.99 of its V.
static const float kRampLow = 0.01;
static const float kRampHigh = 0.99;

/// The length of the object world's axis @p axis (its column), its scale along it.
float axisScale(uint axis)
{
    float3x4 world = draw::world();
    return sqrt((world[0][axis] * world[0][axis] + world[1][axis] * world[1][axis]) + world[2][axis] * world[2][axis]);
}

/// The first UV set @p uv tiled by the object's whole scale along y (u) and z (v), turned about
/// the tiles' centre (u only) by no angle.
float2 tiled(float2 uv)
{
    float2 tiles = ceil(float2(axisScale(1), axisScale(2)));
    float centre = mad(kTileTurnSine, tiles.y * -0.5, tiles.x * -0.5) + tiles.x * 0.5;
    return float2(centre + mad(mad(kTileTurnSine, tiles.y, 0.0), uv.y, tiles.x * uv.x), mad(tiles.y, uv.y, 0.0));
}

/// The distance from @p a to @p b, summed as the game sums it.
float span(float3 a, float3 b)
{
    float3 d = a - b;
    return sqrt((d.x * d.x + d.y * d.y) + d.z * d.z);
}

/// How near the nearer player is, 0..1 over Player Proximity Distance: to the pixel where
/// Vertex Proximity is on, else to the object.
float proximity(Interpolants i)
{
    float3 v = i.viewPosition();
    float3 pixel;
    [ForceUnroll]
    for (uint axis = 0; axis < 3; axis++)
    {
        float4 row = scene::inverseViewRow(axis);
        pixel[axis] = mad(row.z, v.z, mad(row.y, v.y, row.x * v.x)) + row.w;
    }
    float3x4 world = draw::world();
    float3 at = matOn(ZSwitchVertexProximity) ? pixel : float3(world[0].w, world[1].w, world[2].w);
    float3 second = scene::secondPlayerPosition();
    float nearest = min(span(at, scene::playerPosition()), span(at, float3(second.xy, second.z + kSecondPlayerRaise)));
    return saturate(nearest / mat(PlayerProximityDistance));
}

/// @p noise kept, toward 1 by the proximity's @p fade.
float faded(float noise, float fade) { return saturate(noise) * (1.0 - fade) + fade; }
} // namespace diablo4::barrier

/// The barriers' actor: the skinned values and dye, the distortion by the actor's strength
/// before the global's.
public struct VfxActorBarrier : IVfxActor
{
    public static float3 values(Interpolants i) { return actor::vfxValues(); }
    public static float2 distortion(float3 values, float2 mapValue)
    {
        return float2(((mat(UVDistortion1UStrength) * mapValue.x) * values.y) * mat(UVDistortionGlobalStrength),
                      ((mapValue.y * mat(UVDistortion1VStrength)) * values.y) * mat(UVDistortionGlobalStrength));
    }
    public static float3 dye(float3 color) { return VfxActorSkinned.dye(color); }
};

/// How a barrier finishes: its alpha and colour from the recoloured @p recolored, the shaped
/// alpha @p shaped, the depth gap @p gap and the glow @p glow.
public interface IVfxBarrierForm
{
    static float4 finish(Interpolants i, float3 recolored, float shaped, float gap, float glow);
}

/// `vfx_actor_playerProximityBarrier`: the uber's alpha and colour, the shape by the fresnel
/// alpha.
public struct VfxBarrierPlain : IVfxBarrierForm
{
    public static float4 finish(Interpolants i, float3 recolored, float shaped, float gap, float glow)
    {
        float fresneled = shaped * VfxFormAlphaTest.fresnelAlpha(i.texcoord(D4_VFX_FRESNEL));
        float exposure = viewExposure();
        float alpha = vfxBlendAlpha(i, fresneled, gap, exposure);
        return float4(VfxBlendFogPlain.apply(i, vfxBlendColor(recolored, fresneled, glow, exposure)), alpha);
    }
};

/// `vfx_actor_playerProximityBubbleBarrier`: the alpha by the vertex fresnel (held over Fresnel
/// Clamp Minimum) and the soft ramp at the soft fade's inverse, not thresholded; Helltide's
/// water plain.
public struct VfxBarrierBubble : IVfxBarrierForm
{
    public static float4 finish(Interpolants i, float3 recolored, float shaped, float gap, float glow)
    {
        float4 vertexFresnel = i.texcoord(D4_VFX_FRESNEL);
        float fresnel = saturate(clamp(vertexFresnel.x, mat(FresnelClampMinimum), 1.0) * vertexFresnel.y);
        float rampV = clamp(1.0 - forward::softFade(gap, mat(AlphaSoftDistance)), barrier::kRampLow, barrier::kRampHigh);
        float soft = sampleMapWith(vfx::bubbleSoftRamp, rampSampler, float2(VfxBarrierLayout.uv0(i).x, rampV)).x;
        float alpha = saturate((((shaped * fresnel) * soft) * mat(DruidHumanFormAlpha)) * mat(AlphaBrightnessGlobal)) * i.color1().x;

        float exposure = viewExposure();
        float3 albedo = vfxHostileTint(recolored);
        float3 color = vfxWaterAlbedo(matOn(ExposureCompensationEnabled) ? albedo / exposure : albedo);
        float emission = (glow * mat(EmissiveMultiplier)) * mat(RemotePlayerAlphaFadeValue);
        return float4(VfxBlendFogPlain.apply(i, (scene::emissionScale() * emission) * color + color), alpha);
    }
};

/// A player proximity barrier in form @p F.
public struct VfxActorProximityBarrier<F : IVfxBarrierForm> : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float3 values = VfxActorBarrier.values(i);
        float2 tiled = barrier::tiled(VfxBarrierLayout.uv0(i));
        float2 mapped = toSigned(sampleMapWith(vfx::distortionMap1, vfxNoiseSampler,
                                               matTexTransform(D4_MATTEX_BARRIER_DISTORTION, tiled)).xy);
        float2 offset = VfxActorBarrier.distortion(values, mapped);
        float2 noise2Uv = heroVfxMove(barrier::kNoise2Row, tiled, offset * mat(UVDistortionNoise2Strength));
        float noise2 = sampleMapWith(vfx::noiseMap2, vfxNoiseSampler, noise2Uv).x * mat(Noise2AlphaMultiply);
        float2 noise1Uv = heroVfxMove(barrier::kNoise1Row, tiled, offset * mat(UVDistortionNoise1Strength));
        float noise1 = sampleMapWith(vfx::noiseMap1, vfxNoiseSampler, noise1Uv).x * mat(Noise1AlphaMultiply);
        float2 dissolveUv = heroVfxMove(D4_MATTEX_BARRIER_DISSOLVE, tiled, offset * mat(UVDistortionDissolveStrength));
        float dissolveMap = sampleMapWith(vfx::dissolveMap, vfxNoiseSampler, dissolveUv).x;
        float nearness = barrier::proximity(i);

        float2 shapeUv = mat(ZSwitchUVsetsAlpha1) == UvSet.Second ? vfxPair(i, D4_VFX_PAIR_shapeAlt) : vfxPair(i, D4_VFX_PAIR_shape);
        shapeUv = VfxDistortionMapped.move(shapeUv, offset, mat(UVDistortionShapeStrength));
        float shape = vfx::shapeMap.SampleBias(vfxShapeSampler, shapeUv, scene::mipBias() - 2.0).x;
        portableClip(shape - kShapeCutoff);
        float dissolve = vfx::linearDissolve(VfxLayout.dissolveAmount(i), dissolveMap);

        float colorFade = mat(PlayerProximityColorPower) - mat(PlayerProximityColorPower) * nearness;
        float shaped = saturate((shape * barrier::faded(max(noise1, noise2), colorFade)) * mat(AlphaShapeNoiseMultiplier));
        float colorMask = sampleMap(vfx::colorMaskMap, vfxPair(i, D4_VFX_PAIR_colorMask)).x;
        float under = 1.0 - mat(ColorGradientV) * values.z;
        float2 gradient = vfxGradientClamp(float2((shaped * dissolve - shaped) * mat(ColorDissolveInfluence) + shaped,
                                                  (colorMask - under) * mat(ColorMaskAmountOnGradientV) + under));
        float2 colorUv = VfxDistortionMapped.move(vfxPair(i, D4_VFX_PAIR_color), offset, mat(UVDistortionColorStrength));
        bool graded = mat(ZSwitchActorColorMethod) == ColorMethod.Gradient;
        float3 color = sampleMapWith(vfx::colorMap, vfxNoiseSampler, graded ? gradient : colorUv).xyz;
        color = matOn(UseVertexColor) ? color * i.color0().xyz : color;
        float3 recolored = vfxRecolor<VfxActorBarrier>(color * mat(ColorGlobalTint).xyz);

        float alphaFade = mat(PlayerProximityAlphaPower) - mat(PlayerProximityAlphaPower) * nearness;
        float alphaNoise = barrier::faded(max(towardOne(noise1, mat(Noise1AlphaLerpToWhite)), towardOne(noise2, mat(Noise2AlphaLerpToWhite))),
                                          alphaFade);
        float alphaShaped = saturate((mat(AlphaShapeNoiseMultiplier) * shape) * alphaNoise) * dissolve;
        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        return F.finish(i, recolored, alphaShaped, gap, vfxEmissiveMask(i, values));
    }
};
