// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The scars trails leave on the ground (V7), `vfx_ropeOrTrail_uber_decalTrail_parallax_mid` and
// `_normalAOOnly_mid`: one set of surface maps along the trail, sunk by its height if asked, under
// a shape, a swipe and a dissolve. Their root is roots/vfx/decal_surface_ps.slang.

#include "prelude.slangh"

__include "graphs/vfx/decal_trail";

/// Where the surface maps read, from the trail's UV @p uv.
public interface IVfxDecalTrailDepth
{
    static float2 sunk(Interpolants i, float2 uv);
}

public struct VfxDecalTrailFlat : IVfxDecalTrailDepth
{
    public static float2 sunk(Interpolants i, float2 uv) { return uv; }
};

/// Against the view by the colour map's height (w), Parallax Height deep.
public struct VfxDecalTrailSunk : IVfxDecalTrailDepth
{
    public static float2 sunk(Interpolants i, float2 uv)
    {
        float height = sampleMap(albedo, uv).w;
        float3 eye = tangentView(-i.viewPosition(), i);
        float toward = rsqrt(dot(eye, eye));
        float depth = mat(ParallaxHeight) * (height - 1.0);
        return float2((depth * eye.x) * toward + uv.x, uv.y - (depth * eye.y) * toward);
    }
};

/// The surface's colour at @p uv under the glow's mask @p mask.
public interface IVfxDecalTrailAlbedo
{
    static float3 albedo(Interpolants i, float2 uv, float mask);
}

/// `_normalAOOnly`: none; the scar only darkens.
public struct VfxDecalTrailBare : IVfxDecalTrailAlbedo
{
    public static float3 albedo(Interpolants i, float2 uv, float mask) { return float3(0.0, 0.0, 0.0); }
};

/// The colour map toward Emissive Color where it glows, by the vertex's colour, recoloured.
public struct VfxDecalTrailColored : IVfxDecalTrailAlbedo
{
    public static float3 albedo(Interpolants i, float2 uv, float mask)
    {
        float3 color = lerp(sampleMap(::albedo, uv).xyz, mat(EmissiveColor).xyz, mask * mat(EmissiveColorLerp));
        return vfxHostileTint(vfx::damageRemap(vfx::grade(color * i.color0().xyz)));
    }
};

/// The scar, its maps laid backward along the trail (U from its V, V from its U).
public struct VfxDecalTrailScar<P : IVfxDecalTrailDepth, B : IVfxDecalTrailAlbedo> : IVfxDecalSurfaceGraph
{
    public static DecalSurface evaluate(Interpolants i)
    {
        float2 laid = vfxRopeUv(i, mat(PerMeterUVColor1), D4_VFX_PAIR_colorPM, D4_VFX_PAIR_color);
        float2 uv = P.sunk(i, float2(1.0 - laid.y * mat(GlobalScaleV), 1.0 - laid.x * mat(GlobalScaleU)));

        float dissolve = vfx::uberDissolve(VfxLayout.dissolveAmount(i), sampleMapWith(vfx::dissolveMap, vfxNoiseSampler, uv).x);
        float mask = sampleMap(emissiveMaskMap, uv).x;
        float swipe = decalcut::swiped(VfxRopeLayout.values(i).y, sampleMap(vfx::alphaSwipeMap, uv).x);
        // The scale reaches the shape's per-meter set alone.
        float2 perMeter = vfxPair(i, D4_VFX_PAIR_shapePM), base = vfxPair(i, D4_VFX_PAIR_shape);
        float2 shapeUv = float2(1.0 - (matOn(PerMeterUVAlpha1) ? mat(GlobalScaleV) * perMeter.y : base.y),
                                1.0 - (matOn(PerMeterUVAlpha1) ? mat(GlobalScaleU) * perMeter.x : base.x));
        float shape = sampleMapWith(vfx::shapeMap, vfxNoiseSampler, shapeUv).x;
        float alpha = decaltrail::grounded(i, saturate(((shape * dissolve) * swipe) * mat(AlphaBrightnessGlobal)));

        DecalSurface s;
        s.albedo = B.albedo(i, uv, mask);
        s.roughness = mat(Roughness);
        s.metal = gbuffer::encodeMetal(0.0);
        s.ao = sampleMap(ao, uv).x;
        s.normal = normalize(tangentToView(vfx::normalIntensity(unpackNormal(sampleMap(normal, uv).xy)), i));
        s.emission = mat(RemotePlayerAlphaFadeValue) *
                     (decal::maskedGlow(mask * VfxRopeLayout.values(i).x, alpha) / viewExposure());
        s.alpha = alpha;
        return s;
    }
};
