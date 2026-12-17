// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The cinematics' flat emitters: `IGC_genericMote` and `IGC_emission_timeOfDay`.

#include "prelude.slangh"

/// `IGC_genericMote`: one ramp texel picked by the actor, on the facet's flat normal.
public struct EnvIgcGenericMote : IViewGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float3 viewPos = i.viewPosition();
        Surface s;
        s.albedo = sampleMap(env::rampMap, float2(actor::animSeed(), actor::animSeed())).xyz * mat(EnvAlbedoBrightness);
        s.roughness = mat(Roughness);
        s.metal = gbuffer::byteLow5(mat(IGCSpecularIntensity));
        s.ao = 1.0;
        s.normal = cross(ddyCoarse(viewPos), ddxCoarse(viewPos));
        s.emission = mat(IGCEmissiveMax);
        s.coverage = 1.0;
        s.alpha = 1.0;
        return s;
    }
};

/// The time of day's sets: the day map on TEXCOORD7.xy, the night map on 7.zw.
public struct TimeOfDayUvs
{
    public float2 day, night;

    public __init(Interpolants i) { split(i.texcoord7(), day, night); }
};

/// `IGC_emission_timeOfDay`: the night and day maps blended by the time of day.
public struct EnvIgcEmissionTimeOfDay : IViewGraph
{
    public static Surface evaluate(Interpolants i)
    {
        TimeOfDayUvs uv = TimeOfDayUvs(i);
        float3 night = mat(EmissiveMultiplierNight) * sampleMap(env::nightEmissiveMap, uv.night).xyz;
        float3 day = mat(EmissiveMultiplierDay) * sampleMap(albedo, uv.day).xyz;
        Surface s;
        s.albedo = lerp(night, day, scene::daylight()) * mat(ColorGlobalTint).xyz;
        s.roughness = 1.0;
        s.metal = gbuffer::encodeMetal(0.0);
        s.ao = 1.0;
        s.normal = i.viewNormal();
        s.emission = mat(IGCEmissiveMultiplier);
        s.coverage = 1.0;
        s.alpha = 1.0;
        return s;
    }
};
