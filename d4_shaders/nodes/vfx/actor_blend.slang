// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// What `vfx_actor_blend_uber_unlit`'s programs (V3, fork S) add to the VFX uber's nodes: the
// vertex's forward interpolants (the fog's distance, the fade near the players), and the
// pixel's soft dissolve and alpha against the scene's depth, its colour and its fog. The
// instanced `_vertexAnim` forms' wind is VfxInstanceWindNoise (nodes/vertex/wind.slang).

#include "prelude.slangh"

namespace diablo4::vfx
{
/// FOG0: how much of the view ray to world point @p world fogs. Its length past the fog's
/// start, at most its cap, or, where longer, the part of it under the fog's height.
public float blendFogDistance(float3 world)
{
    float3 eye = scene::vfxEyePosition();
    float4 fog = scene::vfxFog();
    float3 d = world - eye;
    float distance = sqrt((d.x * d.x + d.y * d.y) + d.z * d.z);
    float past = max(distance - fog.x, 0.0);
    float under;
    if (eye.z < fog.z)
        under = distance;
    else if (world.z < fog.z)
        under = (eye.z == world.z ? 0.0 : (fog.z - world.z) / (eye.z - world.z)) * distance;
    else
        under = 0.0;
    return max(min(past, fog.w), under);
}

/// How far world point @p world has faded in from player point @p player: 0..1 across the
/// fade's near and far distances, measured from its height above the point, at least its floor.
float blendPlayerFade(float3 world, float3 player)
{
    float4 fade = scene::vfxPlayerFade();
    float3 d = world - player;
    d.z = d.z - fade.w;
    float t = fade.y == fade.x ? 0.0 : (sqrt((d.x * d.x + d.y * d.y) + d.z * d.z) - fade.x) / (fade.y - fade.x);
    return min(max(t, fade.z), 1.0);
}

/// TEXCOORD5: the nearer player's fade (scene::playerPosition, secondPlayerPosition).
public float blendPlayersFade(float3 world)
{
    return min(blendPlayerFade(world, scene::playerPosition()), blendPlayerFade(world, scene::secondPlayerPosition()));
}

/// The forward interpolants of the view-space point @p viewPos: FOG0 and TEXCOORD5, of its
/// world position.
[ForceInline]
public void blendVertexTail(inout Interpolants o, float4 viewPos)
{
    float3 world = mul(scene::inverseView(), viewPos).xyz;
    o.setFog(float4(blendFogDistance(world), 0.0, 0.0, 0.0));
    o.setTexcoord5(float4(blendPlayersFade(world), 0.0, 0.0, 0.0));
}
} // namespace diablo4::vfx

/// The dissolve's fade over the depth gap @p gap: Alpha 2 Soft Distance's where Use Alpha 2
/// Soft Distance is on, else 1.
float vfxAlpha2Soft(float gap)
{
    return matOn(UseAlpha2SoftDistance) ? forward::softFade(gap, mat(Alpha2SoftDistance)) : 1.0;
}

/// The forward dissolve's softness over the depth gap @p gap: vfxAlpha2Soft, inverted by Invert
/// Soft Alpha 2. The G-buffer forms have no gap, and take 1 for it (vfxDissolve).
float vfxBlendSoftness(float gap)
{
    float soft = vfxAlpha2Soft(gap);
    return matOn(InvertSoftAlpha2) ? 1.0 - soft : soft;
}

/// The waterfalls' alpha's dissolve over the depth gap @p gap, its map read at @p uv: the vertex
/// alpha in the amount too, and the softness never inverted. Their colour gradient keeps
/// vfxBlendShape's.
float vfxWaterfallDissolve(Interpolants i, float2 uv, float gap)
{
    float amount = ((VfxLayout.dissolveAmount(i) * i.color0().w) * mat(AlphaDissolve)) * vfxAlpha2Soft(gap);
    return vfx::uberDissolve(amount, sampleMapWith(vfx::dissolveMap, vfxNoiseSampler, uv).x);
}

/// vfxShape with the forward dissolve: the vertex's amount scaled by @p softness; the colour
/// gradient's v before the colour mask's pull (vfxBlendMaskedV).
VfxShape vfxBlendShapeUnmasked<N : IVfxNoise, D : IVfxDistortion>(Interpolants i, float3 values, float2 offset,
                                                                  float softness)
{
    float2 dissolveUv = D.move(vfxPair(i, D4_VFX_PAIR_dissolve), offset, mat(UVDistortionDissolveStrength));
    float dissolveMap = sampleMapWith(vfx::dissolveMap, vfxNoiseSampler, dissolveUv).x;
    float2 noise1Uv = D.move(vfxPair(i, D4_VFX_PAIR_noise1), offset, mat(UVDistortionNoise1Strength));
    VfxShape v;
    v.noise1 = sampleMapWith(vfx::noiseMap1, vfxNoiseSampler, noise1Uv).x;
    v.noise2 = N.second<D>(i, offset);
    float2 shapeUv = mat(ZSwitchUVsetsAlpha1) == UvSet.Second ? vfxPair(i, D4_VFX_PAIR_shapeAlt) : vfxPair(i, D4_VFX_PAIR_shape);
    shapeUv = D.move(shapeUv, offset, mat(UVDistortionShapeStrength));
    v.shape = vfx::shapeMap.SampleBias(vfxShapeSampler, shapeUv, scene::mipBias() - 2.0).x;
    portableClip(v.shape - kShapeCutoff);

    v.dissolve = vfx::uberDissolve((mat(AlphaDissolve) * VfxLayout.dissolveAmount(i)) * softness, dissolveMap);
    float shapeNoise = mat(AlphaShapeNoiseMultiplier) * N.shape(v.noise1, v.noise2);
    float shaped = saturate((v.shape * shapeNoise - shapeNoise) * mat(ShapeMaskColorGradientInfluence) + shapeNoise);
    v.gradient = float2((shaped * v.dissolve - shaped) * mat(ColorDissolveInfluence) + shaped,
                        1.0 - mat(ColorGradientV) * values.z);
    return v;
}

/// The colour gradient's v @p under pulled toward the colour mask.
float vfxBlendMaskedV(Interpolants i, float under)
{
    float colorMask = sampleMap(vfx::colorMaskMap, vfxPair(i, D4_VFX_PAIR_colorMask)).x;
    return (colorMask - under) * mat(ColorMaskAmountOnGradientV) + under;
}

/// vfxBlendShape's whole node: the colour gradient's v masked.
VfxShape vfxBlendShape<N : IVfxNoise, D : IVfxDistortion>(Interpolants i, float3 values, float2 offset, float softness)
{
    VfxShape v = vfxBlendShapeUnmasked<N, D>(i, values, offset, softness);
    v.gradient.y = vfxBlendMaskedV(i, v.gradient.y);
    return v;
}

/// The forward alpha from the shape's @p shaped: the vertex's, the soft edge and the fade out
/// over the depth gap @p gap, the druid's, the exposure's, the threshold, the remote player's.
float vfxBlendAlpha(Interpolants i, float shaped, float gap, float exposure)
{
    float soft = forward::softFade(gap, mat(AlphaSoftDistance));
    float alpha = matOn(UseVertexAlpha) ? shaped * i.color0().w : shaped;
    alpha = alpha * (matOn(InvertSoftAlpha) ? 1.0 - soft : soft);
    float fadeOut = forward::softFade(gap, mat(AlphaSoftFadeOutDistance));
    alpha = matOn(UseAlphaSoftFadeOutDistance) ? (1.0 - fadeOut) * alpha : alpha;
    alpha = saturate((mat(AlphaBrightnessGlobal) * mat(DruidHumanFormAlpha)) * alpha);
    alpha = saturate((alpha * i.color1().x) * forward::exposureAlpha(exposure));
    return forward::thresholded(alpha) * mat(RemotePlayerAlphaFadeValue);
}

/// The forward colour: the hostile tint, over the exposure where compensated, toward
/// Helltide's water (darkened by the shape's alpha @p shaped), lit by its emission.
float3 vfxBlendColor(float3 recolored, float shaped, float glow, float exposure)
{
    float3 albedo = vfxHostileTint(recolored);
    float3 color = matOn(ExposureCompensationEnabled) ? albedo / exposure : albedo;
    float3 sea = scene::helltideWaterColor();
    float3 water = (((sea * vfx::kWaterDarken) * shaped + sea) - color) * vfxWet() + color;
    color = matOn(RecolorForHelltideWater) ? water : color;
    float emission = (glow * mat(EmissiveMultiplier)) * mat(RemotePlayerAlphaFadeValue);
    return (scene::emissionScale() * emission) * color + color;
}

/// What a blend form lays over its colour.
public interface IVfxBlendFog
{
    static float3 apply(Interpolants i, float3 color);
}

/// `_vertexAnim`: the effects' fog alone.
public struct VfxBlendFogPlain : IVfxBlendFog
{
    public static float3 apply(Interpolants i, float3 color)
    {
        return forward::fogged(color, i.fog().x, VfxForwardLayout.fogDensity(i), i.viewPosition());
    }
};

/// The plain forms: the effects' fog, then the frame's fog volumes; the far face's depth is
/// read through the exposure's sampler (s2, as the game binds it).
public struct VfxBlendFogVolume : IVfxBlendFog
{
    public static float3 apply(Interpolants i, float3 color)
    {
        return forward::foggedVolumes(color, i.viewPosition(), i.fog().x, VfxForwardLayout.fogDensity(i), i.position().xy,
                                      passSampler3, exposureSampler);
    }
};
