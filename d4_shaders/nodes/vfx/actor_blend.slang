// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// What `vfx_actor_blend_uber_unlit`'s programs (V3, fork S) add to the VFX uber's nodes: the
// vertex's forward interpolants (the fog's distance, the fade near the players), the
// instanced `_vertexAnim` forms' wind, turned into the object by the instance's rows, and
// the pixel's soft dissolve and alpha against the scene's depth, its colour and its fog.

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

/// VertexWindNoise on the instance stream: the world's wind and the material's offset are
/// turned into the object by the instance's normal rows (TEXCOORD13..15) rather than
/// CBCommon's. Its float order is VertexWindNoise's.
public struct VfxInstanceWindNoise<let kNoise4 : int, let kNoise3 : int, let kMask : int> : vertex::IAnim
{
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float3x3 rows = float3x3(v.texcoord13().xyz, v.texcoord14().xyz, v.texcoord15().xyz);
        float3 offset = float3(mat(WorldXOffsetVertexAnim), mat(WorldYOffsetVertexAnim), mat(WorldZOffsetVertexAnim));
        offset = mat(ZSwitchActorOffsetSpace) == OffsetSpace.Object ? offset : mul(offset, rows);
        float2 wind = normalize(mul(scene::worldWind(), rows) + vertex::kWindNudge).xy *
                      mat(WindDirectionOffsetMetersVertexAnim);
        float3 centre = float3(offset.xy + wind, offset.z);

        float mode = mat(VertexMoveDirection);
        float3 dir = mode == MoveDirection.Normal ? normal
                   : mode == MoveDirection.Tangent ? v.tangent().xyz
                   : mode == MoveDirection.VertexColor ? v.color0().xyz * 2.0 - 1.0
                   : normal;
        float3 reach = dir * mat(VertexNormalOffsetIntensityVertexAnimation);
        float3 low = matOn(VertexNormalClampMinTo0VertexAnim) ? float3(0.0, 0.0, 0.0) : centre - reach;

        float noise = saturate((vertex::noise4Map.SampleLevel(d4Sampler1, windNoiseUv(v, mat(ZSwitchUVsetsNoise4), kNoise4), 0.0).x *
                                mat(NoiseMultiplyContrastFactorVertexAnimation)) *
                               vertex::noise3Map.SampleLevel(d4Sampler1, windNoiseUv(v, mat(ZSwitchUVsetsNoise3), kNoise3), 0.0).x);
        float mask = vertex::maskMap.SampleLevel(d4Sampler0, windNoiseUv(v, mat(ZSwitchUVsetsMask1), kMask), 0.0).x;
        position = (((centre + reach) - low) * noise + low) * mask + position;
    }
};

namespace diablo4::vfx
{
/// ln 2, by its bits (the literal rounds a step off).
public static const float kLn2 = asfloat(0x3F317218u);
} // namespace diablo4::vfx

/// The forward dissolve's softness over the depth gap @p gap: Alpha 2 Soft Distance's fade
/// where Use Alpha 2 Soft Distance is on (else 1), inverted by Invert Soft Alpha 2. The
/// G-buffer forms have no gap, and take 1 for it (vfxDissolve).
float vfxBlendSoftness(float gap)
{
    float soft = matOn(UseAlpha2SoftDistance) ? forward::softFade(gap, mat(Alpha2SoftDistance)) : 1.0;
    return matOn(InvertSoftAlpha2) ? 1.0 - soft : soft;
}

/// vfxShape with the forward dissolve: the vertex's amount scaled by @p softness.
VfxShape vfxBlendShape<N : IVfxNoise, D : IVfxDistortion>(Interpolants i, float3 values, float2 offset, float softness)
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

    v.dissolve = forward::uberDissolve((mat(AlphaDissolve) * VfxLayout.dissolveAmount(i)) * softness, dissolveMap);
    float shapeNoise = mat(AlphaShapeNoiseMultiplier) * N.shape(v.noise1, v.noise2);
    float shaped = saturate((v.shape * shapeNoise - shapeNoise) * mat(ShapeMaskColorGradientInfluence) + shapeNoise);
    float colorMask = sampleMap(vfx::colorMaskMap, vfxPair(i, D4_VFX_PAIR_colorMask)).x;
    float under = 1.0 - mat(ColorGradientV) * values.z;
    v.gradient = float2((shaped * v.dissolve - shaped) * mat(ColorDissolveInfluence) + shaped,
                        (colorMask - under) * mat(ColorMaskAmountOnGradientV) + under);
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
        return forward::fogged(color, i.fog().x, i.texcoord5().x, i.viewPosition());
    }
};

/// The plain forms: the effects' fog, then the froxel volume's in-scatter and a local fog
/// volume's (the frame's 134 and 225..227, [inferred]), which dim both by what they hide.
public struct VfxBlendFogVolume : IVfxBlendFog
{
    public static float3 apply(Interpolants i, float3 color)
    {
        float3 viewPos = i.viewPosition();
        float hidden = 1.0 - forward::fogTransmittance(i.fog().x, i.texcoord5().x);
        float3 fog = forward::fogColor(i.fog().x, viewPos) * hidden;

        // The local volume's thickness in front of the point: from its near face (227, view
        // z) to its far one (226, a depth; read through the exposure's sampler, s2 as the
        // game binds it), with its colour (xyz) and density (w) in 225.
        float2 uv = scene::screenFromPixel(i.position().xy);
        float near = pass227.SampleLevel(passSampler3, uv, 0.0).x;
        float4 local = pass225.SampleLevel(passSampler3, uv, 0.0);
        float farZ = gbuffer::viewPositionFromDepth(uv, pass226.SampleLevel(exposureSampler, uv, 0.0).x).z;
        float4 volume = scene::localFogVolume();
        float thickness = max(((near - viewPos.z) + volume.x) + farZ, 0.0);
        float density = (local.w * volume.y) * thickness;
        float depth = ((volume.w * (volume.z + volume.y)) * local.w) * thickness;

        // The froxels' in-scatter (xyz) and transmittance (w) at the point's slice.
        float4 froxels = scene::froxelFog();
        float4 froxel = pass134.Sample(passSampler3, float3(uv, log2(-viewPos.z) / froxels.x));
        float3 scatter = froxel.xyz * froxels.y;
        float transmit = (froxel.w - 1.0) * froxels.y + 1.0;
        float3 inLocal = ((local.xyz * volume.w) * density) * transmit;
        float through = saturate(exp2((depth - log2(transmit) * vfx::kLn2) * forward::kNegLog2E));
        return (((fog * through + scatter) + inLocal) + (through - through * hidden) * color);
    }
};
