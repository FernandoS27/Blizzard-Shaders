// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The world-space lit trail (V5 round 2, fork T), `vfx_ropeOrTrail_uber_worldSpace_lit_pbr_pbrTex`:
// the lit `_pbrTex` trail's maps (graphs/vfx/trail_lit.slang), each on the world's UV (the
// pixel's world xy, scaled, turned with the object if asked, through the map's transform) or
// on the trail's sets, without the depth's fades or the fresnel and the dye, shown on the
// navmesh alone if asked. Its root is roots/vfx/particle_ps.slang; its vertex graph
// graphs/vertex/vfx/trail_world.slang.

#include "prelude.slangh"

__include "graphs/vfx/actor";

namespace diablo4::vfx
{
/// A map's UV by its UV type @p type (TrailUvType): the trail's set, its per-meter set, or
/// @p fromWorld.
public float2 worldTrailUv(Interpolants i, float type, float2 fromWorld, int perMeterSet, int base)
{
    if (type == TrailUvType.Trail)
        return vfxPair(i, base);
    if (type == TrailUvType.PerMeter)
        return vfxPair(i, perMeterSet);
    return fromWorld;
}

/// The world xy of view-space point @p P.
public float2 trailGround(float3 P)
{
    return float2(vertex::applyRow(scene::inverseViewRow(0), P), vertex::applyRow(scene::inverseViewRow(1), P));
}

/// The navmesh map's UV at world point @p ground (CBStatic 102..103).
public float2 navmeshUv(float2 ground)
{
    float4 u = scene::navmeshRow(0), v = scene::navmeshRow(1);
    return float2(u.y * ground.y + u.x * ground.x + u.z, v.y * ground.y + v.x * ground.x + v.z);
}
} // namespace diablo4::vfx

/// The interpolant after the pairs: the object's world x and y (xy) and its x axis's x and y
/// (zw), which turn the world's UV.
public struct VfxTrailWorldLayout
{
    [ForceInline] public static float4 turn(Interpolants i) { return i.texcoord(D4_VFX_WORLD_AT); }

    /// The world's UV at world point @p ground: scaled by World Space Texture Scale, turned
    /// with the object if World Space UV Mode asks.
    public static float2 world(Interpolants i, float2 ground)
    {
        float2 scaled = float2(mat(WorldSpaceTextureScale) * ground.x, mat(WorldSpaceTextureScale) * ground.y);
        float4 axis = turn(i);
        float angle = atan2(axis.w, axis.z);
        float c = cos(angle), s = sin(angle);
        float2 turned = float2(mad(scaled.y, c, -(scaled.x * s)), mad(scaled.y, s, c * scaled.x));
        return mat(WorldSpaceUVMode) == WorldUvMode.Turned ? turned : scaled;
    }
};

/// The trail's colour: its map, on the world's UV (Color UV Type) or its set; or (bit 4) read
/// along a gradient whose U is the shape's alpha through the dissolve. Each takes the alpha's
/// shape term in its own order.
public interface IVfxTrailWorldColor
{
    static float3 color<D : IVfxRopeDistortion>(Interpolants i, float2 world, float2 offset, float shaped, float dissolve);
    /// The shape by the alpha's noise and Alpha Shape Noise Multiplier.
    static float alphaShape(float shape, float noise);
}

public struct VfxTrailWorldColorMapped : IVfxTrailWorldColor
{
    public static float3 color<D : IVfxRopeDistortion>(Interpolants i, float2 world, float2 offset, float shaped,
                                                       float dissolve)
    {
        float2 uv = mat(ColorUVType) == TrailUvType.World ? uvTransform(D4_VFX_WORLD_color, world) :
                                                            vfxPair(i, D4_VFX_PAIR_color);
        return sampleMapWith(vfx::colorMap, vfxNoiseSampler, D.move(uv, offset, mat(UVDistortionColorStrength))).xyz *
               i.color0().xyz;
    }
    public static float alphaShape(float shape, float noise) { return (shape * noise) * mat(AlphaShapeNoiseMultiplier); }
};

public struct VfxTrailWorldColorGradient : IVfxTrailWorldColor
{
    public static float3 color<D : IVfxRopeDistortion>(Interpolants i, float2 world, float2 offset, float shaped,
                                                       float dissolve)
    {
        float gradientU = (shaped * dissolve - shaped) * mat(ColorDissolveInfluence) + shaped;
        float2 uv = float2(gradientU, 1.0 - VfxRopeLayout.values(i).z);
        return sampleMapWith(vfx::colorMap, gradientSampler, uv).xyz * i.color0().xyz;
    }
    public static float alphaShape(float shape, float noise) { return (mat(AlphaShapeNoiseMultiplier) * shape) * noise; }
};

/// The world-space lit trail: the noises (N), distortion (D) and colour (C) of the lit trail,
/// its maps on the world's UV or the trail's, graded and remapped, lit per pixel under the fog.
public struct VfxTrailWorldForward<N : IVfxNoise, D : IVfxRopeDistortion, C : IVfxTrailWorldColor> : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float3 P = i.viewPosition();
        float2 ground = vfx::trailGround(P);
        float2 world = VfxTrailWorldLayout.world(i, ground);

        float2 offset = D.offset(i);
        float2 dissolveUv = vfx::worldTrailUv(i, mat(DissolveMaskUVTypeRopeOrTrail), uvTransform(D4_VFX_WORLD_dissolve, world),
                                              D4_VFX_PAIR_dissolvePM, D4_VFX_PAIR_dissolve);
        float dissolveMap = sampleMapWith(vfx::dissolveMap, vfxNoiseSampler,
                                          D.move(dissolveUv, offset, mat(UVDistortionDissolveStrength))).x;
        float2 noise1Uv = vfx::worldTrailUv(i, mat(Noise1UVTypeRopeOrTrail), uvTransform(D4_VFX_WORLD_noise1, world),
                                            D4_VFX_PAIR_noise1PM, D4_VFX_PAIR_noise1);
        float noise1 = sampleMapWith(vfx::noiseMap1, vfxNoiseSampler, D.move(noise1Uv, offset, mat(UVDistortionNoise1Strength))).x;
        float2 noise2Uv = vfx::worldTrailUv(i, mat(Noise2UVTypeRopeOrTrail), uvTransform(D4_VFX_WORLD_noise2, world),
                                            D4_VFX_PAIR_noise2PM, D4_VFX_PAIR_noise2);
        float noise2 = N.sample(D.move(noise2Uv, offset, mat(UVDistortionNoise2Strength)));
        float2 shapeUv = vfxRopeUv(i, mat(PerMeterUVAlpha1), D4_VFX_PAIR_shapePM, D4_VFX_PAIR_shape);
        shapeUv = D.moveFused(shapeUv, offset, mat(UVDistortionShapeStrength));
        float shape = matOn(PerMeterUVAlpha1) ? sampleMapWith(vfx::shapeMap, d4Sampler0, shapeUv).x :
                                                sampleMapWith(vfx::shapeMap, rampSampler, shapeUv).x;
        portableClip(shape - kShapeCutoff);

        float dissolve = vfx::uberDissolve(VfxLayout.dissolveAmount(i), dissolveMap);
        float shaped = saturate((shape * N.shape(noise1, noise2)) * mat(AlphaShapeNoiseMultiplier));
        float3 color = C.color<D>(i, world, offset, shaped, dissolve);
        float3 recolored = vfxHostileTint(vfx::damageRemap(vfx::grade(color)));
        float3 albedo = saturate(recolored);

        // The alpha's noise is the shape's, unclamped with one map.
        float white1 = towardOne(noise1, mat(Noise1AlphaLerpToWhite));
        float white2 = towardOne(noise2, mat(Noise2AlphaLerpToWhite));
        float alpha = saturate((saturate(C.alphaShape(shape, N.shape(white1, white2))) * dissolve) * mat(AlphaBrightnessGlobal));
        float navmesh = navmeshMap.Sample(passSampler1, vfx::navmeshUv(ground)).x;
        alpha = matOn(OnlyDisplayOnNavmeshSurfaces) ? navmesh * alpha : alpha;
        float exposure = viewExposure();
        alpha = forward::thresholded(saturate((alpha * i.color0().w) * forward::exposureAlpha(exposure)));
        float faded = alpha * mat(RemotePlayerAlphaFadeValue);

        // The emissive mask's world UV is its transform's offset alone.
        float2 maskUv = vfx::worldTrailUv(i, mat(EmissiveTypeRopeOrTrail), uvTransformOffset(D4_VFX_WORLD_mask),
                                          D4_VFX_PAIR_maskPM, D4_VFX_PAIR_mask);
        float glow = sampleMap(emissiveMaskMap, D.move(maskUv, offset, mat(UVDistortionEmissiveMapStrength))).x *
                     VfxRopeLayout.values(i).x;
        glow = (saturate(faded) * glow - glow) * mat(MaskEmissiveByAlpha) + glow;
        glow = mat(RemotePlayerAlphaFadeValue) * (glow / exposure);

        float2 normalUv = vfx::worldTrailUv(i, mat(Normal1UVTypeRopeOrTrail), uvTransform(D4_VFX_WORLD_normal, world),
                                            D4_VFX_PAIR_normalPM, D4_VFX_PAIR_normal);
        float3 n = vfx::normalIntensity(unpackNormal(sampleMap(vfx::normalMap,
                                                               D.move(normalUv, offset, mat(UVDistortionNormal1Strength))).xy));
        float2 roughnessUv = vfx::worldTrailUv(i, mat(Roughness1TypeRopeOrTrail), uvTransform(D4_VFX_WORLD_roughness, world),
                                               D4_VFX_PAIR_roughnessPM, D4_VFX_PAIR_roughness);
        float roughness = saturate(mat(Roughness) *
                                   sampleMap(vfx::roughnessMap, D.move(roughnessUv, offset, mat(UVDistortionRoughness1Strength))).x);
        pixellight::Pixel px = pixellight::pixel(P, normalize(tangentToView(n, i)), normalize(-P), albedo,
                                                 saturate(mat(Metalness)), roughness);
        float3 lit = pixellight::shade(px, albedo * glow, vfxNoiseSampler);
        // The fog volumes' far depth shares the exposure's sampler.
        return float4(forward::foggedVolumes(lit, P, i.fog().x, VfxForwardLayout.fogDensity(i), i.position().xy, passSampler1,
                                             exposureSampler),
                      faded);
    }
};
