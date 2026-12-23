// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The meshes laid over the scene as decals (V7): `vfx_actor_weaponTrail_grounded`, the scar a
// weapon's trail leaves on the ground, and `scene_def_gdeca_basic`, the environment's own. Their
// root is roots/vfx/decal_surface_ps.slang; their vertex programs the instanced ones.

#include "prelude.slangh"

__include "graphs/vfx/actor";

/// `vfx_actor_weaponTrail_grounded`: a black scar, its normal and occlusion sunk by the colour
/// map's height (w), Env Pom Height deep; under a shape, a swipe and a dissolve.
public struct VfxDecalWeaponTrail : IVfxDecalSurfaceGraph
{
    public static DecalSurface evaluate(Interpolants i)
    {
        float dissolveMap = sampleMapWith(vfx::dissolveMap, vfxNoiseSampler, vfxPair(i, D4_VFX_PAIR_dissolve)).x;
        float dissolve = decalcut::dissolved(VfxLayout.dissolveAmount(i), dissolveMap);
        float swipeMap = sampleMap(vfx::alpha2Map, vfxPair(i, D4_VFX_PAIR_swipe)).x;
        float swipe = decalcut::swiped(VfxRopeLayout.values(i).y, swipeMap);
        float shape = sampleMapWith(vfx::shapeMap, vfxShapeSampler, vfxPair(i, D4_VFX_PAIR_shape)).x;
        float shaped = (shape * dissolve) * swipe;
        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);

        float2 uv = vfxPair(i, D4_VFX_PAIR_color);
        float height = 1.0 - sampleMap(albedo, uv).w;
        float3 eye = tangentView(-i.viewPosition(), i);
        float toward = rsqrt(dot(eye, eye));
        float2 sink = float2(((mat(EnvPomHeight) * height) * eye.x) * toward, ((height * mat(EnvPomHeight)) * eye.y) * toward);
        float2 normalUv = groundedUv(mat(GroundedNormalUVMode), vfxPair(i, D4_VFX_PAIR_normal), uv, sink);
        float3 n = vfx::normalIntensity(unpackNormal(sampleMap(normal, normalUv).xy));
        float2 aoUv = groundedUv(mat(GroundedAOUVMode), vfxPair(i, D4_VFX_PAIR_ao), uv, sink);

        DecalSurface s;
        s.albedo = float3(0.0, 0.0, 0.0);
        s.roughness = matOn(RecolorForHelltideWater) ? vfxWet() * (vfx::kWaterRoughness - shaped) + shaped : 0.0;
        s.metal = gbuffer::encodeMetal(0.0);
        s.ao = sampleMap(ao, aoUv).x;
        s.normal = normalize(tangentToView(rsqrt(dot(n, n)) * n, i));
        s.emission = 0.0;
        s.alpha = vfxBlendAlpha(i, shaped, gap, viewExposure());
        return s;
    }

    /// A map's UV by its mode @p mode: its own set @p own, the same sunk by @p sink, or the
    /// colour map's @p uv sunk.
    static float2 groundedUv(float mode, float2 own, float2 uv, float2 sink)
    {
        if (mode == GroundedUvMode.Own)
            return own;
        if (mode == GroundedUvMode.OwnSunk)
            return float2(own.x - sink.x, sink.y + own.y);
        return float2(uv.x - sink.x, sink.y + uv.y);
    }
};

/// Where `scene_def_gdeca_basic` packs its maps' sets, each on the first UV set.
public struct VfxDecalSceneLayout
{
    public static float2 metal(Interpolants i) { return i.texcoord7().xy; }
    public static float2 albedo(Interpolants i) { return i.texcoord7().zw; }
    public static float2 normal(Interpolants i) { return i.texcoord8().xy; }
    public static float2 dyeMask(Interpolants i) { return i.texcoord8().zw; }
    public static float2 roughness(Interpolants i) { return i.texcoord9().xy; }
};

/// `scene_def_gdeca_basic`: the environment's surface under the world dye, by the colour map's
/// alpha and the vertex's.
public struct VfxDecalScene : IVfxDecalSurfaceGraph
{
    public static DecalSurface evaluate(Interpolants i)
    {
        float2 uv = VfxDecalSceneLayout.albedo(i);
        float4 base = sampleMap(albedo, uv);
        float3 dyed = env::worldDyed(base.xyz, worldPosition(i), viewToWorld(i.viewNormal()), VfxDecalSceneLayout.dyeMask(i));
        // The surface maps on their own sets, or all on the colour map's.
        bool shared = mat(StandardTextureUVType) == UvSet.First;

        DecalSurface s;
        s.albedo = matOn(EnvWorldDyeActive) ? dyed : base.xyz;
        s.normal = normalize(tangentToView(unpackNormal(sampleMap(normal, shared ? uv : VfxDecalSceneLayout.normal(i)).xy), i));
        s.roughness = sampleMap(roughness, shared ? uv : VfxDecalSceneLayout.roughness(i)).x;
        s.metal = gbuffer::encodeMetalOver(sampleMap(metal, shared ? uv : VfxDecalSceneLayout.metal(i)).x,
                                           mat(SpecularReflectance));
        s.ao = 1.0;
        s.emission = 0.0;
        s.alpha = base.w * i.color0().w;
        return s;
    }
};
