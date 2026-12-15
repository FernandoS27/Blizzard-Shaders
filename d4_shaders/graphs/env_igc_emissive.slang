// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The cinematics' flat emitters: `IGC_genericMote` and `IGC_emission_timeOfDay`.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// `IGC_genericMote`: one ramp texel picked by the actor, on the facet's flat normal.
public struct EnvIgcGenericMote : ID4ViewGraph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition();
        D4Surface s;
        s.albedo = d4Sample(tex89, float2(gActor[58].w, gActor[58].w)).xyz * mat(EnvAlbedoBrightness);
        s.roughness = mat(Roughness);
        s.metal = round(mat(IGCSpecularIntensity) * 31.0) * 0.00392156886;
        s.ao = 1.0;
        s.normal = cross(d4DdyCoarse(p), d4DdxCoarse(p));
        s.emission = mat(IGCEmissiveMax);
        s.coverage = 1.0;
        s.alpha = 1.0;
        return s;
    }
};

/// `IGC_emission_timeOfDay`: the night and day maps blended by the time of day.
public struct EnvIgcEmissionTimeOfDay : ID4ViewGraph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float4 uv = i.texcoord7();
        float3 night = mat(EmissiveMultiplierNight) * d4Sample(tex13, uv.zw).xyz;
        float3 day = mat(EmissiveMultiplierDay) * d4Sample(albedo, uv.xy).xyz;
        D4Surface s;
        s.albedo = lerp(night, day, d4Wetness().x) * mat(ColorGlobalTint).xyz;
        s.roughness = 1.0;
        s.metal = d4EncodeMetal(0.0);
        s.ao = 1.0;
        s.normal = i.viewNormal();
        s.emission = mat(IGCEmissiveMultiplier);
        s.coverage = 1.0;
        s.alpha = 1.0;
        return s;
    }
};
