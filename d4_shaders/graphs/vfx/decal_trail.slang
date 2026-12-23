// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The trails laid on the ground as decals (V7), `vfx_ropeOrTrail_uber_decalTrail` and its unlit
// and world-space forms: the forward trail's maps and UV sets (graphs/vfx/trail.slang), held to
// the navmesh if asked. Their roots are roots/vfx/decal_surface_ps.slang and, unlit,
// roots/vfx/particle_ps.slang; their vertex programs the ropes'.

#include "prelude.slangh"

__include "graphs/vfx/actor";
__include "graphs/vfx/trail_world";

/// What a decal trail paints: its colour, its alpha and its glow over the exposure.
struct VfxDecalTrailPaint
{
    float3 color;
    float alpha;
    float glow;
};

namespace diablo4::decaltrail
{
/// The shaped alpha @p shaped on the ground: held to the navmesh if asked, by the vertex's alpha
/// and the exposure's, above the threshold.
float grounded(Interpolants i, float shaped)
{
    float navmesh = navmeshMap.Sample(passSampler1, scene::navmeshUv(vfx::trailGround(i.viewPosition()))).x;
    float alpha = matOn(OnlyDisplayOnNavmeshSurfaces) ? navmesh * shaped : shaped;
    alpha = saturate((alpha * i.color0().w) * forward::exposureAlpha(viewExposure()));
    return forward::thresholded(alpha) * mat(RemotePlayerAlphaFadeValue);
}

/// The trail's glow under its alpha.
float glow(Interpolants i, float alpha) { return decal::maskedGlow(VfxRopeLayout.values(i).x, alpha); }

/// The surface the paint @p p makes, with tangent-space normal @p n.
DecalSurface surface(Interpolants i, VfxDecalTrailPaint p, float3 n)
{
    DecalSurface s;
    s.albedo = vfxHostileTint(p.color);
    s.roughness = mat(Roughness);
    s.metal = gbuffer::encodeMetal(mat(Metalness));
    s.ao = 1.0;
    s.normal = normalize(tangentToView(vfx::normalIntensity(n), i));
    s.emission = mat(RemotePlayerAlphaFadeValue) * (p.glow / viewExposure());
    s.alpha = p.alpha;
    return s;
}
} // namespace diablo4::decaltrail

/// The trail's colour, the forward trail's (IVfxRopeColor); each takes the alpha's shape term in its
/// own order.
public interface IVfxDecalTrailColor
{
    static float3 color<D : IVfxRopeDistortion>(Interpolants i, float2 offset, float fresnel, float shaped,
                                                float dissolve);
    /// The shape by the alpha's noise and Alpha Shape Noise Multiplier.
    static float alphaShape(float shape, float noise);
}

public struct VfxDecalTrailColorMapped : IVfxDecalTrailColor
{
    public static float3 color<D : IVfxRopeDistortion>(Interpolants i, float2 offset, float fresnel, float shaped,
                                                       float dissolve)
    {
        return VfxRopeColorMapped.color<D>(i, offset, fresnel, shaped, dissolve);
    }
    public static float alphaShape(float shape, float noise) { return VfxTrailWorldColorMapped.alphaShape(shape, noise); }
};

public struct VfxDecalTrailColorGradient : IVfxDecalTrailColor
{
    public static float3 color<D : IVfxRopeDistortion>(Interpolants i, float2 offset, float fresnel, float shaped,
                                                       float dissolve)
    {
        return VfxRopeColorGradient.color<D>(i, offset, fresnel, shaped, dissolve);
    }
    public static float alphaShape(float shape, float noise) { return VfxTrailWorldColorGradient.alphaShape(shape, noise); }
};

/// The trail's paint: each map on its own or per-meter UV set, the colour and alpha fresnels from
/// the view, its dissolve soft against the scene.
VfxDecalTrailPaint vfxDecalTrailPaint<N : IVfxNoise, D : IVfxRopeDistortion, C : IVfxDecalTrailColor>(Interpolants i)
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
    float2 shapeUv = vfxRopeUv(i, mat(PerMeterUVAlpha1), D4_VFX_PAIR_shapePM, D4_VFX_PAIR_shape);
    shapeUv = D.moveFused(shapeUv, offset, mat(UVDistortionShapeStrength));
    float shape = matOn(PerMeterUVAlpha1) ? sampleMapWith(vfx::shapeMap, d4Sampler0, shapeUv).x :
                                            sampleMapWith(vfx::shapeMap, rampSampler, shapeUv).x;
    portableClip(shape - kShapeCutoff);

    float facing = vfxRopeFacing(i);
    float colorFresnel = vfxRopeFresnel(facing, mat(FresnelPowerColor), mat(FresnelSlopeColor), mat(FresnelInverseColor));
    float dissolve = vfx::uberDissolve(forward::uberDissolveAmount(VfxLayout.dissolveAmount(i), gap), dissolveMap);
    float shaped = saturate((shape * N.shape(noise1, noise2)) * mat(AlphaShapeNoiseMultiplier));
    float3 color = C.color<D>(i, offset, colorFresnel, shaped, dissolve);

    float white1 = towardOne(noise1, mat(Noise1AlphaLerpToWhite));
    float white2 = towardOne(noise2, mat(Noise2AlphaLerpToWhite));
    float alpha = saturate(C.alphaShape(shape, N.alpha(white1, white2))) * dissolve;
    alpha = alpha * vfxRopeFresnel(facing, mat(FresnelPower), mat(FresnelSlope), mat(FresnelInverse));

    VfxDecalTrailPaint p;
    p.color = vfx::damageRemap(vfx::grade(color));
    p.alpha = decaltrail::grounded(i, saturate(alpha * mat(AlphaBrightnessGlobal)));
    p.glow = decaltrail::glow(i, p.alpha);
    return p;
}

/// `vfx_ropeOrTrail_uber_decalTrail`: the paint as a surface; its normal map, on the noises'
/// sampler, stays where the distortion moves the rest.
public struct VfxDecalTrail<N : IVfxNoise, D : IVfxRopeDistortion, C : IVfxDecalTrailColor> : IVfxDecalSurfaceGraph
{
    public static DecalSurface evaluate(Interpolants i)
    {
        VfxDecalTrailPaint p = vfxDecalTrailPaint<N, D, C>(i);
        float2 uv = vfxRopeUv(i, mat(PerMeterUVNormal), D4_VFX_PAIR_normalPM, D4_VFX_PAIR_normal);
        return decaltrail::surface(i, p, unpackNormal(sampleMapWith(vfx::normalMap, vfxNoiseSampler, uv).xy));
    }
};

/// `_unlit`: the paint over the lit scene, its glow over its colour, under the fog.
public struct VfxDecalTrailUnlit<N : IVfxNoise, D : IVfxRopeDistortion, C : IVfxDecalTrailColor> : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        VfxDecalTrailPaint p = vfxDecalTrailPaint<N, D, C>(i);
        float3 rgb = vfxHostileTint(p.color) / viewExposure();
        float glow = mat(RemotePlayerAlphaFadeValue) * p.glow;
        float3 lit = ((rgb * glow) * scene::emissionScale()) + rgb;
        return float4(forward::fogged(lit, i.fog().x, VfxForwardLayout.fogDensity(i), i.viewPosition()), p.alpha);
    }
};

/// `_worldSpace_unlit`, which is lit: each map but the shape on the world's UV, the trail's or its
/// per-meter one, by its UV type; no fresnel, no soft dissolve.
public struct VfxDecalTrailWorld<N : IVfxNoise, D : IVfxRopeDistortion, C : IVfxTrailWorldColor> : IVfxDecalSurfaceGraph
{
    public static DecalSurface evaluate(Interpolants i)
    {
        float2 world = VfxTrailWorldLayout.world(i, vfx::trailGround(i.viewPosition()));
        float2 offset = D.offset(i);
        float2 noise2Uv = vfx::worldTrailUv(i, mat(Noise2UVTypeRopeOrTrail), uvTransform(D4_VFX_WORLD_noise2, world),
                                            D4_VFX_PAIR_noise2PM, D4_VFX_PAIR_noise2);
        float noise2 = N.sample(D.move(noise2Uv, offset, mat(UVDistortionNoise2Strength)));
        float2 noise1Uv = vfx::worldTrailUv(i, mat(Noise1UVTypeRopeOrTrail), uvTransform(D4_VFX_WORLD_noise1, world),
                                            D4_VFX_PAIR_noise1PM, D4_VFX_PAIR_noise1);
        float noise1 = sampleMapWith(vfx::noiseMap1, vfxNoiseSampler, D.move(noise1Uv, offset, mat(UVDistortionNoise1Strength))).x;
        float2 dissolveUv = vfx::worldTrailUv(i, mat(DissolveMaskUVTypeRopeOrTrail), uvTransform(D4_VFX_WORLD_dissolve, world),
                                              D4_VFX_PAIR_dissolvePM, D4_VFX_PAIR_dissolve);
        float dissolveMap = sampleMapWith(vfx::dissolveMap, vfxNoiseSampler,
                                          D.move(dissolveUv, offset, mat(UVDistortionDissolveStrength))).x;
        float2 shapeUv = vfxRopeUv(i, mat(PerMeterUVAlpha1), D4_VFX_PAIR_shapePM, D4_VFX_PAIR_shape);
        shapeUv = D.moveFused(shapeUv, offset, mat(UVDistortionShapeStrength));
        float shape = matOn(PerMeterUVAlpha1) ? sampleMapWith(vfx::shapeMap, d4Sampler0, shapeUv).x :
                                                sampleMapWith(vfx::shapeMap, rampSampler, shapeUv).x;
        portableClip(shape - kShapeCutoff);

        float dissolve = vfx::uberDissolve(VfxLayout.dissolveAmount(i), dissolveMap);
        float shaped = saturate((shape * N.shape(noise1, noise2)) * mat(AlphaShapeNoiseMultiplier));
        float3 color = C.color<D>(i, world, offset, shaped, dissolve);

        float white1 = towardOne(noise1, mat(Noise1AlphaLerpToWhite));
        float white2 = towardOne(noise2, mat(Noise2AlphaLerpToWhite));
        float alpha = saturate(C.alphaShape(shape, N.alpha(white1, white2))) * dissolve;

        VfxDecalTrailPaint p;
        p.color = vfx::damageRemap(vfx::grade(color));
        p.alpha = decaltrail::grounded(i, saturate(alpha * mat(AlphaBrightnessGlobal)));
        p.glow = decaltrail::glow(i, p.alpha);
        float2 normalUv = vfx::worldTrailUv(i, mat(Normal1UVTypeRopeOrTrail), uvTransform(D4_VFX_WORLD_normal, world),
                                            D4_VFX_PAIR_normalPM, D4_VFX_PAIR_normal);
        return decaltrail::surface(i, p, unpackNormal(sampleMap(vfx::normalMap, normalUv).xy));
    }
};
