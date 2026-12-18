// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The world boss's spawn pools (V5 round 3, fork H): `worldBoss_abyssLord_spawnPool_wind` and
// `_soulercoasters`, model surfaces laid over the scene. Two maps a small distortion moves give
// the colour, the vertex's fresnel (TEXCOORD9) brightens it; it takes the uber's recolour, the
// hostile tint and the water, its alpha the forward uber's. Root: roots/vfx/particle_ps.slang.

#include "prelude.slangh"

__include "graphs/vfx/actor_blend";

/// Where the pools' vertex program leaves what it passes: four UV pairs from TEXCOORD7, the
/// vertex's fresnel on TEXCOORD9.
public struct VfxSpawnPoolLayout
{
    [ForceInline] public static float2 warpUv(Interpolants i) { return i.texcoord7().xy; }
    [ForceInline] public static float2 colorUv(Interpolants i) { return i.texcoord7().zw; }
    [ForceInline] public static float2 alphaUv(Interpolants i) { return i.texcoord8().xy; }
    [ForceInline] public static float2 poolUv(Interpolants i) { return i.texcoord8().zw; }
    [ForceInline] public static float fresnel(Interpolants i) { return i.texcoord9().x; }
};

/// How far the distortion throws the colour's two maps: read 0..1, centred.
static const float kSpawnPoolThrow = 0.04;
static const float kSpawnPoolThrowOffset = -0.02;

/// The pool's colour @p recolored: the hostile tint, over the exposure where compensated,
/// toward Helltide's water (darkened by the alpha's @p shaped). vfxBlendColor without emission.
float3 vfxSpawnPoolColor(float3 recolored, float shaped, float exposure)
{
    float3 albedo = vfxHostileTint(recolored);
    float3 color = matOn(ExposureCompensationEnabled) ? albedo / exposure : albedo;
    float3 sea = scene::helltideWaterColor();
    float3 water = (((sea * vfx::kWaterDarken) * shaped + sea) - color) * vfxWet() + color;
    return matOn(RecolorForHelltideWater) ? water : color;
}

/// The sampler a pool reads its colour and alpha maps through: the pool map's, or its own.
public interface IVfxSpawnPoolMaps
{
    static float3 tint(float2 uv);
    static float alpha(float2 uv);
}

public struct VfxSpawnPoolMapsShared : IVfxSpawnPoolMaps
{
    public static float3 tint(float2 uv) { return sampleMap(vfx::colorMap, uv).xyz; }
    public static float alpha(float2 uv) { return sampleMap(vfx::spawnPoolAlphaMap, uv).x; }
};

public struct VfxSpawnPoolMapsOwn : IVfxSpawnPoolMaps
{
    public static float3 tint(float2 uv) { return sampleMapWith(vfx::colorMap, vfxShapeSampler, uv).xyz; }
    public static float alpha(float2 uv) { return sampleMapWith(vfx::spawnPoolAlphaMap, vfxShapeSampler, uv).x; }
};

/// A spawn pool: the pool map (pair 3) by the colour map (pair 1), both moved by the distortion
/// (pair 0), by the doubled fresnel; the colour map's red alone where @p kColorRed (the
/// soulercoasters). The alpha map (pair 2), by Alpha Dissolve where @p kDissolved (the wind).
public struct VfxSpawnPool<M : IVfxSpawnPoolMaps, let kColorRed : bool, let kDissolved : bool> : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float2 warp = sampleMapWith(vfx::distortionMap1, vfxNoiseSampler, VfxSpawnPoolLayout.warpUv(i)).xy * kSpawnPoolThrow +
                      kSpawnPoolThrowOffset;
        float3 pool = sampleMap(vfx::spawnPoolMap, warp + VfxSpawnPoolLayout.poolUv(i)).xyz;
        float3 tint = M.tint(warp + VfxSpawnPoolLayout.colorUv(i));
        float3 color = ((VfxSpawnPoolLayout.fresnel(i) * 2.0) * pool) * (kColorRed ? tint.xxx : tint);
        color = matOn(UseVertexColor) ? color * i.color0().xyz : color;
        float3 recolored = vfxRecolor<VfxActorSkinned>(color * mat(ColorGlobalTint).xyz);

        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        float alphaMap = M.alpha(VfxSpawnPoolLayout.alphaUv(i));
        float shaped = kDissolved ? alphaMap * mat(AlphaDissolve) : alphaMap;
        float exposure = viewExposure();
        float alpha = vfxBlendAlpha(i, shaped, gap, exposure);
        return float4(vfxSpawnPoolColor(recolored, shaped, exposure), alpha);
    }
};
