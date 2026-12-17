// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `goatman_corrupted`: the albedo corrupted towards a second map by a mask,
// tinted by the emissive map's ramp, the actor's hit flash and a fresnel that
// darkens the rims; light passes through in the subsurface map's colour.

#include "prelude.slangh"

public struct EnvGoatmanCorrupted : ITranslucentGraph
{
    public static Surface evaluate(Interpolants i)
    {
        ActorPbrUvs uv = ActorPbrUvs.goatman(i);
        float facing = abs(dot(normalize(-i.viewPosition()), i.viewNormal()));
        float power = mat(AlphaDissolvePowerMax) - mat(AlphaDissolvePowerMax) * mat(ColorLerp);
        float corrupt = saturate(pow(sampleMap(actor::dissolveSwipeMap, uv.dissolve).x, power));
        float glow = sampleMap(emissiveMaskMap, uv.emissive).x;
        float4 base = sampleMap(albedo, uv.albedo);
        float3 color = lerp(base.rgb, sampleMap(actor::variantAlbedoMap, uv.secondAlbedo).rgb, corrupt);
        color = lerp(color, sampleMap(env::rampMap, float2(glow, glow)).rgb, mat(EmissiveColorLerp) * glow);
        float3 flashed = actor::hitFlashColor() * (1.0 - saturate(pow(facing, mat(HitflashAddPower)))) +
                         saturate(actor::hitFlashTint() + saturate(pow(facing, mat(HitflashMultPower)))) * color;

        Surface s;
        s.albedo = saturate(pow(facing, mat(FresnelColorPower))) * flashed;
        s.roughness = sampleMap(roughness, uv.roughness).x;
        s.metal = 0.0;
        s.ao = sampleMap(ao, uv.ao).x;
        s.normal = unpackNormal(sampleMap(normal, uv.normal).xy);
        s.emission = mat(EmissiveMultiplier) * glow * saturate(pow(facing, mat(FresnelPower)));
        s.coverage = 1.0;
        s.alpha = base.a;
        return s;
    }

    public static float4 translucency(Surface s, Interpolants i)
    {
        float4 sss = sampleMap(actor::translucencyMap, ActorPbrUvs.goatman(i).translucency);
        return env::thinTranslucency(true, sss.rgb * sss.w);
    }
};
