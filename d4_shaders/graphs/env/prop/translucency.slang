// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_opaque_physicalTranslucency`: EnvPropBasic's surface on the UV
// sets one along (the albedo in TEXCOORD7.zw), with the layered blends' light
// passing through. Where UseAlbedoAsTranslucencyColor says, the game takes the
// albedo map's alpha, not its colour, for the light's colour.
// `actor_def_gbuff_glass`: EnvGlass with the props' hit flash.

#include "prelude.slangh"
__include "graphs/env/prop/basic";
__include "graphs/env/scene/variants";

public struct EnvPropPhysicalTranslucency : ITranslucentGraph
{
    public static Surface evaluate(Interpolants i)
    {
        env::Uvs uv = PropTranslucentLayout.uvs(i).maps;
        float4 base = sampleMap(albedo, uv.albedo);
        Surface s = env::standardMaps(uv, uv.standard());
        s.albedo = env::propAlbedo(base, uv.dyeMask, i);

        float threshold = ditherThreshold(i.position().xy);
        float emission = env::propGlow(uv.emissive, threshold);
        s.emission = matOn(ENVEmissiveExposureCompensation) ? unexposed(emission) : emission;
        s.coverage = ditherVisible(i, threshold);
        s.alpha = base.a;
        env::propHitFlashOn(s, i);
        return s;
    }

    public static float4 translucency(Surface s, Interpolants i)
    {
        env::TranslucentUvs uv = PropTranslucentLayout.uvs(i);
        Surface alphaColored = s;
        alphaColored.albedo = sampleMap(albedo, uv.maps.albedo).www;
        return env::layered2Translucency(alphaColored, uv.translucency);
    }
};

public struct EnvActorGlass : ITranslucentGraph
{
    public static Surface evaluate(Interpolants i)
    {
        Surface s = EnvGlass.evaluate(i);
        env::propHitFlashOn(s, i);
        return s;
    }

    public static float4 translucency(Surface s, Interpolants i) { return EnvGlass.translucency(s, i); }
};

/// `prop_def_gbuff_basic_translucent`: the world-dyed prop with a day/night glow
/// (sharpened where UseSharpen says) and the hit flash; its translucency map (on
/// the first set) tints the dyed colour, as a banner's does.
public struct EnvPropTranslucent : ITranslucentGraph
{
    public static Surface evaluate(Interpolants i)
    {
        env::Uvs uv = PropTranslucentLayout.uvs(i).maps;
        float threshold = ditherThreshold(i.position().xy);
        Surface s = env::standardSurface(uv, i, threshold);
        float glow = (dayNightEmissive() * mat(EnvEmissiveMultiplier)) *
                     env::sharpenedMask(sampleMap(emissiveMaskMap, uv.emissive).x);
        s.emission = ditheredGlow(glow, threshold);
        env::propHitFlashOn(s, i);
        return s;
    }

    /// The dye stays inside the choice here, as the game's program reads it.
    public static float4 translucency(Surface s, Interpolants i)
    {
        env::TranslucentUvs uv = PropTranslucentLayout.uvs(i);
        float4 base = sampleMap(albedo, uv.maps.albedo);
        float3 color = matOn(EnvWorldDyeActive) ?
            env::worldDyed(base.rgb, worldPosition(i), viewToWorld(i.viewNormal()), uv.maps.dyeMask) : base.rgb;
        float4 t = sampleMap(env::translucencyMap, uv.translucency);
        return env::thinTranslucency(t, t.a * color * env::translucencyTint(t));
    }
};
