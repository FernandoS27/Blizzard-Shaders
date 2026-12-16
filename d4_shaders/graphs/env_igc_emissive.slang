// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The cinematics' flat emitters: `IGC_genericMote` and `IGC_emission_timeOfDay`.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

/// `IGC_genericMote`: one ramp texel picked by the actor, on the facet's flat normal.
public struct EnvIgcGenericMote : IViewGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float3 viewPos = i.viewPosition();
        Surface s;
        s.albedo = sampleMap(tex89, float2(gActor[58].w, gActor[58].w)).xyz * mat(EnvAlbedoBrightness);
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

/// `IGC_emission_timeOfDay`: the night and day maps blended by the time of day.
public struct EnvIgcEmissionTimeOfDay : IViewGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float4 uv = i.texcoord7();
        float3 night = mat(EmissiveMultiplierNight) * sampleMap(tex13, uv.zw).xyz;
        float3 day = mat(EmissiveMultiplierDay) * sampleMap(albedo, uv.xy).xyz;
        Surface s;
        s.albedo = lerp(night, day, scene::wetness().x) * mat(ColorGlobalTint).xyz;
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
