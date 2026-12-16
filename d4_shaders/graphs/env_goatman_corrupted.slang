// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `goatman_corrupted`: the albedo corrupted towards a second map by a mask,
// tinted by the emissive map's ramp, the actor's hit flash and a fresnel that
// darkens the rims; light passes through in the subsurface map's colour.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

public struct EnvGoatmanCorrupted : ITranslucentGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float4 uv01 = i.texcoord7(), uv23 = i.texcoord8(), uv45 = i.texcoord9(), uv67 = i.texcoord10();
        float facing = abs(dot(normalize(-i.viewPosition()), i.viewNormal()));
        float power = mat(AlphaDissolvePowerMax) - mat(AlphaDissolvePowerMax) * mat(ColorLerp);
        float corrupt = saturate(pow(sampleMap(tex94, uv45.zw).x, power));
        float glow = sampleMap(tex86, uv67.xy).x;
        float4 base = sampleMap(albedo, uv01.zw);
        float3 color = lerp(base.rgb, sampleMap(tex11, uv23.zw).rgb, corrupt);
        color = lerp(color, sampleMap(tex89, float2(glow, glow)).rgb, mat(EmissiveColorLerp) * glow);
        float3 flashed = actor::hitFlashColor() * (1.0 - saturate(pow(facing, mat(HitflashAddPower)))) +
                         saturate(actor::hitFlashTint() + saturate(pow(facing, mat(HitflashMultPower)))) * color;

        Surface s;
        s.albedo = saturate(pow(facing, mat(FresnelColorPower))) * flashed;
        s.roughness = sampleMap(roughness, uv67.zw).x;
        s.metal = 0.0;
        s.ao = sampleMap(ao, uv23.xy).x;
        s.normal = unpackNormal(sampleMap(normal, uv45.xy).xy);
        s.emission = mat(EmissiveMultiplier) * glow * saturate(pow(facing, mat(FresnelPower)));
        s.coverage = 1.0;
        s.alpha = base.a;
        return s;
    }

    public static float4 translucency(Surface s, Interpolants i)
    {
        float4 sss = sampleMap(tex104, i.texcoord7().xy);
        return env::thinTranslucency(true, sss.rgb * sss.w);
    }
};
