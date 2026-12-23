// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The effect decals on the world's UV (V7), `vfx_decal_uber_*_worldSpace*` and the generated
// `_worldSpaceFull`: the uber (graphs/vfx/decal.slang) with each map read across the world or
// across the decal, as the map's UV type asks. The world's UV is the world-space trail's
// (graphs/vfx/trail_world.slang). The ones along a flow map are in graphs/vfx/decal_flow.slang.

#include "prelude.slangh"

__include "graphs/vfx/decal";
__include "graphs/vfx/trail_world";

/// Which maps lie on the world.
public interface IVfxDecalRoute
{
    static bool onWorld(int set);
}

/// By their UV types, whose 1 (TrailUvType.Trail) is the decal's own place. The shape has none:
/// it lies across the decal.
public struct VfxDecalRouteTyped : IVfxDecalRoute
{
    public static bool onWorld(int set)
    {
        if (set == D4_VFX_PAIR_dissolve)
            return mat(DissolveMaskUVType) != TrailUvType.Trail;
        if (set == D4_VFX_PAIR_noise1)
            return mat(Noise1UVType) != TrailUvType.Trail;
        if (set == D4_VFX_PAIR_noise2)
            return mat(Noise2UVType) != TrailUvType.Trail;
        if (set == D4_VFX_PAIR_swipe)
            return mat(Alpha3UVType) != TrailUvType.Trail;
        if (set == D4_VFX_PAIR_color)
            return mat(ColorUVType) == TrailUvType.World;
        if (set == D4_VFX_PAIR_emissive)
            return mat(EmissiveUVType) != TrailUvType.Trail;
        if (set == D4_VFX_PAIR_normal)
            return mat(Normal1UVType) != TrailUvType.Trail;
        if (set == D4_VFX_PAIR_roughness)
            return mat(Roughness1UVType) != TrailUvType.Trail;
        if (set == D4_VFX_PAIR_distortion)
            return mat(DistortionUVType) != TrailUvType.Trail;
        if (set == D4_VFX_PAIR_distortion2)
            return mat(Distortion2UVType) != TrailUvType.Trail;
        return false;
    }
};

/// `_worldSpaceFull`'s: the emissive mask lies across the decal, and the maps it has no type for
/// (the normal, the roughness) on the world.
public struct VfxDecalRouteFull : IVfxDecalRoute
{
    public static bool onWorld(int set) { return set != D4_VFX_PAIR_emissive && VfxDecalRouteTyped.onWorld(set); }
};

/// A decal's pixel and the world's UV under it.
public struct VfxDecalGround
{
    public DecalPixel pixel;
    public float2 world;

    /// By World Space Texture Scale alone, or turned with the decal as well where its mode asks.
    public __init(DecalPixel p)
    {
        pixel = p;
        world = p.world.xy * mat(WorldSpaceTextureScale);
    }
    public __init(DecalPixel p, Interpolants i)
    {
        pixel = p;
        world = VfxTrailWorldLayout.world(i, p.world.xy);
    }

    /// The pixel as the map on UV set @p set takes it: across the world where R says so.
    public DecalPixel laid<R : IVfxDecalRoute>(int set)
    {
        DecalPixel p = pixel;
        p.across = R.onWorld(set) ? world : pixel.across;
        return p;
    }
};

/// Where a world-space decal's maps read. Built from the pixel alone, as the uber's are, the
/// world's UV does not turn.
public interface IVfxDecalWorldMaps : IVfxDecalMaps
{
    __init(DecalPixel p, Interpolants i);
    /// The pixel as the map on UV set @p set takes it, unmoved.
    DecalPixel laid(int set);
}

public struct VfxDecalMapsWorld : IVfxDecalWorldMaps
{
    VfxDecalGround ground;
    public __init(DecalPixel p) { ground = VfxDecalGround(p); }
    public __init(DecalPixel p, Interpolants i) { ground = VfxDecalGround(p, i); }
    public DecalPixel laid(int set) { return ground.laid<VfxDecalRouteTyped>(set); }
    public float2 uv(int set, float strength) { return laid(set).uv(set); }
};

/// `_worldSpaceFull`'s, whose world's UV never turns with the decal.
public struct VfxDecalMapsWorldFull : IVfxDecalWorldMaps
{
    VfxDecalGround ground;
    public __init(DecalPixel p) { ground = VfxDecalGround(p); }
    public __init(DecalPixel p, Interpolants i) { ground = VfxDecalGround(p); }
    public DecalPixel laid(int set) { return ground.laid<VfxDecalRouteFull>(set); }
    public float2 uv(int set, float strength) { return laid(set).uv(set); }
};

/// The distortion (`105`) moves the world's UV itself, and by it every map on the world. The
/// shape's own strength moves it by the whole of that UV, as the game has it.
public struct VfxDecalMapsWorldShifted : IVfxDecalWorldMaps
{
    VfxDecalGround ground;
    __init(VfxDecalGround still)
    {
        ground = still;
        ground.world += VfxDecalMapsDistorted(still.pixel).offset;
    }
    public __init(DecalPixel p) { this = VfxDecalMapsWorldShifted(VfxDecalGround(p)); }
    public __init(DecalPixel p, Interpolants i) { this = VfxDecalMapsWorldShifted(VfxDecalGround(p, i)); }
    public DecalPixel laid(int set) { return ground.laid<VfxDecalRouteTyped>(set); }
    public float2 uv(int set, float strength)
    {
        float2 at = laid(set).uv(set);
        return set == D4_VFX_PAIR_shape ? ground.world * strength + at : at;
    }
};

/// How far the unlit ones' distortion moves a map, before the map's own strength.
public interface IVfxDecalWorldDistortion
{
    static float2 offset(VfxDecalGround ground);
}

public struct VfxDecalWorldDistortionOne : IVfxDecalWorldDistortion
{
    public static float2 offset(VfxDecalGround ground)
    {
        return VfxDecalMapsDistorted(ground.laid<VfxDecalRouteTyped>(D4_VFX_PAIR_distortion)).offset;
    }
};

/// By two maps (`105`, `106`), each about its middle.
public struct VfxDecalWorldDistortionTwo : IVfxDecalWorldDistortion
{
    static float2 map(Texture2D<float4> distortion, int set, VfxDecalGround ground)
    {
        return sampleMapWith(distortion, vfxNoiseSampler, ground.laid<VfxDecalRouteTyped>(set).uv(set)).xy - 0.5;
    }
    public static float2 offset(VfxDecalGround ground)
    {
        float2 first = map(vfx::distortionMap1, D4_VFX_PAIR_distortion, ground);
        float2 second = map(vfx::distortionMap2, D4_VFX_PAIR_distortion2, ground);
        return float2(first.x * mat(UVDistortion1UStrength) + second.x * mat(UVDistortion2UStrength),
                      first.y * mat(UVDistortion1VStrength) + second.y * mat(UVDistortion2VStrength)) *
               mat(UVDistortionGlobalStrength);
    }
};

public struct VfxDecalMapsWorldDistorted<D : IVfxDecalWorldDistortion> : IVfxDecalWorldMaps
{
    VfxDecalGround ground;
    float2 offset;
    __init(VfxDecalGround still)
    {
        ground = still;
        offset = D.offset(still);
    }
    public __init(DecalPixel p) { this = VfxDecalMapsWorldDistorted<D>(VfxDecalGround(p)); }
    public __init(DecalPixel p, Interpolants i) { this = VfxDecalMapsWorldDistorted<D>(VfxDecalGround(p, i)); }
    public DecalPixel laid(int set) { return ground.laid<VfxDecalRouteTyped>(set); }
    public float2 uv(int set, float strength) { return offset * strength + laid(set).uv(set); }
};

/// The gradient takes the shape under its noise, both whole, and nothing is cut.
public struct VfxDecalShapeProduct : IVfxDecalShape
{
    public static float sample<A : IVfxDecalMaps>(A at) { return vfxDecalShapeMap(at); }
    public static float gradient(float shape, float noise)
    {
        return saturate((noise * mat(AlphaShapeNoiseMultiplier)) * shape);
    }
    public static float alpha<A : IVfxDecalMaps>(A at, float whitened) { return VfxDecalShapeSoft.alpha(at, whitened); }
};

/// The cut shape, whose gradient scales it before the noise.
public struct VfxDecalShapeCutScaled : IVfxDecalShape
{
    public static float sample<A : IVfxDecalMaps>(A at) { return VfxDecalShapeCut.sample(at); }
    public static float gradient(float shape, float noise)
    {
        return saturate((mat(AlphaShapeNoiseMultiplier) * shape) * noise);
    }
    public static float alpha<A : IVfxDecalMaps>(A at, float whitened) { return VfxDecalShapeCut.alpha(at, whitened); }
};

/// The gradient, dissolved as the dissolve map's corner says: `_worldSpaceFull` gives the map no
/// UV there, and the decal's own to the alpha.
public struct VfxDecalColorGradientCorner : IVfxDecalColor
{
    public static float4 paint<A : IVfxDecalMaps, N : IVfxDecalNoise, H : IVfxDecalShape>(A at, float keep)
    {
        float corner = sampleMapWith(vfx::dissolveMap, vfxNoiseSampler, float2(0.0, 0.0)).x;
        return VfxDecalColorGradient.paint<A, N, H>(at, vfx::uberDissolve(decal::dissolveAmount(), corner));
    }
};

/// The normal map (`47`) by Normal Intensity: one that lies on the world is turned to the view
/// from there, not from the decal's box.
public float3 vfxDecalWorldNormal(Interpolants i, float3 mapped)
{
    float3 normal = vfx::normalIntensity(mapped);
    return mat(Normal1UVType) == TrailUvType.World ? normalize(mul((float3x3)scene::view(), normal)) : decal::viewNormal(i, normal);
}

/// The decal's glow by the emissive mask (`86`), read where the maps are.
float vfxDecalWorldGlow<A : IVfxDecalMaps>(A at)
{
    return sampleMap(emissiveMaskMap, at.uv(D4_VFX_PAIR_emissive, mat(UVDistortionEmissiveMapStrength))).x * decal::glow();
}

/// The lit uber on the world's UV: a normal, a roughness and a masked glow.
public struct VfxDecalWorld<A : IVfxDecalWorldMaps, P : IVfxDecalPaint> : IVfxDecalGraph
{
    public static DecalSurface evaluate(DecalPixel p, Interpolants i)
    {
        A at = A(p, i);
        VfxDecalPaint paint = P.paint(at.laid(D4_VFX_PAIR_swipe), at);
        float2 finish = VfxDecalFinishRoughness.roughnessAo(at.laid(D4_VFX_PAIR_roughness));
        DecalSurface s;
        s.albedo = paint.color;
        s.roughness = finish.x;
        s.metal = gbuffer::encodeMetal(mat(Metalness));
        s.ao = finish.y;
        s.normal = vfxDecalWorldNormal(i, vfxDecalNormalMap(at));
        s.emission = mat(RemotePlayerAlphaFadeValue) * (decal::maskedGlow(vfxDecalWorldGlow(at), paint.alpha) / viewExposure());
        s.alpha = paint.alpha;
        return s;
    }
};

/// The unlit uber on the world's UV, with a masked glow.
public struct VfxDecalWorldUnlit<A : IVfxDecalWorldMaps, P : IVfxDecalPaint> : IVfxDecalForwardGraph
{
    public static float4 evaluate(DecalPixel p, Interpolants i)
    {
        A at = A(p, i);
        VfxDecalPaint paint = P.paint(at.laid(D4_VFX_PAIR_swipe), at);
        float glow = mat(RemotePlayerAlphaFadeValue) * decal::maskedGlow(vfxDecalWorldGlow(at), paint.alpha);
        float3 color = paint.color / viewExposure();
        return float4((glow * color) * scene::emissionScale() + color, paint.alpha);
    }
};
