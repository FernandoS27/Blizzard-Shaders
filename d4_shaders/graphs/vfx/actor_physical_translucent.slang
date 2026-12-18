// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The physically translucent env surfaces drawn forward on the opaque layer (V5 round 5, fork
// T1): `scene_def_opaque_softBlendDithered_PhysicalTranslucency` and its prop's dissolving form.
// Each is its G-buffer form's surface (graphs/env/scene/variants.slang, graphs/env/prop/
// translucency_dissolve.slang) lit here instead, the light through it from behind added
// (nodes/vfx/actor_lighting_through.slang), then fogged with the volumes; its alpha a dither of
// its soft edge against the scene's depth, and the screen velocity beside it
// (roots/vfx/forward_velocity_ps.slang).

#include "prelude.slangh"
__include "graphs/vfx/actor_transparent_env";
__include "graphs/env/scene/variants";
__include "graphs/env/prop/translucency_dissolve";

/// A physically translucent front: its G-buffer form's surface (its emission the glow, cut where
/// its coverage is half or under), and where the light through it takes its colour: the
/// translucency map's UV and the albedo Use Albedo as Translucency Color lays over that map; its
/// alpha from the surface's and @p edge, the soft edge's dither (0 or 1).
public interface IVfxThroughFront
{
    static Surface surface(Interpolants i);
    static float2 throughUv(Interpolants i);
    static float3 throughAlbedo(Interpolants i);
    static float alpha(Surface g, float edge);
}

/// `scene_def_opaque_softBlendDithered_PhysicalTranslucency`: EnvPhysicalTranslucency's surface,
/// the light through it coloured before the HSV shift; its alpha the soft edge's alone.
public struct VfxThroughScene : IVfxThroughFront
{
    public static Surface surface(Interpolants i) { return EnvPhysicalTranslucency.evaluate(i); }
    public static float2 throughUv(Interpolants i) { return PropTranslucentLayout.uvs(i).translucency; }
    public static float3 throughAlbedo(Interpolants i)
    {
        return env::physicalTranslucencyColor(i, PropTranslucentLayout.uvs(i).maps);
    }
    public static float alpha(Surface g, float edge) { return edge; }
};

/// The forward dissolving prop's sets: the albedo on TEXCOORD9.xy, the translucency and the
/// occlusion's second set on 10, its third and the dissolve on 11, the dye's mask and the emissive
/// on 12.
public struct VfxThroughPropUvs
{
    public static DissolvePropUvs uvs(Interpolants i)
    {
        DissolvePropUvs u;
        u.maps.albedo = i.texcoord9().xy;
        split(i.texcoord10(), u.translucency, u.maps.aoSecond);
        split(i.texcoord11(), u.maps.aoThird, u.dissolve);
        split(i.texcoord12(), u.maps.dyeMask, u.maps.emissive);
        return u;
    }
};

/// PropDissolveTranslucent on the forward sets.
public struct PropDissolveThrough : IPropDissolve
{
    public static DissolvePropUvs uvs(Interpolants i) { return VfxThroughPropUvs.uvs(i); }
    public static env::Dissolve dissolve(Interpolants i, float2 mapUv)
    {
        return PropDissolveTranslucent.dissolve(i, mapUv);
    }
    public static float3 color(float4 base, env::Uvs maps, Interpolants i)
    {
        return PropDissolveTranslucent.color(base, maps, i);
    }
};

/// `prop_def_opaque_softBlendDithered_physicalTranslucency_dissolve`: the dissolving prop's
/// surface, the light through it coloured before the edge and the hit flash; its alpha the
/// surface's by the soft edge's.
public struct VfxThroughPropDissolve : IVfxThroughFront
{
    public static Surface surface(Interpolants i) { return EnvPropDissolveOf<PropDissolveThrough>.evaluate(i); }
    public static float2 throughUv(Interpolants i) { return PropDissolveThrough.uvs(i).translucency; }
    public static float3 throughAlbedo(Interpolants i)
    {
        env::Uvs maps = PropDissolveThrough.uvs(i).maps;
        return PropDissolveThrough.color(sampleMap(albedo, maps.albedo), maps, i);
    }
    public static float alpha(Surface g, float edge) { return g.alpha * edge; }
};

/// The light a front passes through: the translucency map toward its albedo, tinted by
/// Translucency Tint Color; Translucency Scale Factor between the night and day factors by the
/// daylight; Translucency Thickness.
actorlight::Through vfxThrough<S : IVfxThroughFront>(Interpolants i)
{
    actorlight::Through t;
    t.color = saturate(lerp(sampleMap(env::translucencyMap, S.throughUv(i)).rgb, S.throughAlbedo(i),
                            mat(UseAlbedoAsTranslucencyColor)) * mat(TranslucencyTintColor).xyz);
    t.strength = mat(TranslucencyScaleFactor) *
                 lerp(mat(TranslucencyFactorNight), mat(TranslucencyFactorDay), scene::daylight());
    t.thickness = mat(TranslucencyThickness);
    return t;
}

/// The physically translucent surface of front @p S, its normal turned by @p F: lit with the
/// light through it, fogged; its alpha the front's, from 1 where its soft edge (Env Soft Alpha
/// Distance) reaches the pixel's dither threshold, else 0.
public struct VfxActorPhysicalTranslucent<S : IVfxThroughFront, F : IVfxLitFacing> : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float3 P = i.viewPosition();
        float2 pixel = i.position().xy;
        Surface g = S.surface(i);
        float soft = forward::softFade(forward::depthGap(P.z, pixel), mat(EnvSoftAlphaDistance));
        float alpha = S.alpha(g, soft >= ditherThreshold(pixel) ? 1.0 : 0.0);
        portableClip(g.coverage > 0.5 ? 1.0 : -1.0);

        VfxLitSurface s = vfxLitFromSurface(g, i);
        pixellight::Pixel px = pixellight::pixel(P, F.turn(normalize(s.normal), i), normalize(-P), s.albedo, s.metal,
                                                 s.roughness);
        float3 lit = actorlight::shadeThrough(px, s.ao, s.emission, vfxThrough<S>(i), passSampler3);
        // The fog volumes' far depth shares the exposure's sampler.
        return float4(forward::foggedVolumes(lit, P, i.fog().x, VfxForwardLayout.fogDensity(i), pixel, passSampler1,
                                             exposureSampler),
                      alpha);
    }
};
