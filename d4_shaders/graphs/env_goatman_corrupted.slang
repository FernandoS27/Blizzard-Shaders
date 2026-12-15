// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `goatman_corrupted`: the albedo corrupted towards a second map by a mask,
// tinted by the emissive map's ramp, the actor's hit flash and a fresnel that
// darkens the rims; light passes through in the subsurface map's colour.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

public struct EnvGoatmanCorrupted : ID4TranslucentGraph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float4 uv01 = i.texcoord7(), uv23 = i.texcoord8(), uv45 = i.texcoord9(), uv67 = i.texcoord10();
        float facing = abs(dot(normalize(-i.viewPosition()), i.viewNormal()));
        float power = mat(AlphaDissolvePowerMax) - mat(AlphaDissolvePowerMax) * mat(ColorLerp);
        float corrupt = saturate(pow(d4Sample(tex94, uv45.zw).x, power));
        float glow = d4Sample(tex86, uv67.xy).x;
        float4 base = d4Sample(albedo, uv01.zw);
        float3 color = lerp(base.rgb, d4Sample(tex11, uv23.zw).rgb, corrupt);
        color = lerp(color, d4Sample(tex89, float2(glow, glow)).rgb, mat(EmissiveColorLerp) * glow);
        float3 flashed = d4HitFlashColor() * (1.0 - saturate(pow(facing, mat(HitflashAddPower)))) +
                         saturate(d4HitFlashTint() + saturate(pow(facing, mat(HitflashMultPower)))) * color;

        D4Surface s;
        s.albedo = saturate(pow(facing, mat(FresnelColorPower))) * flashed;
        s.roughness = d4Sample(roughness, uv67.zw).x;
        s.metal = 0.0;
        s.ao = d4Sample(ao, uv23.xy).x;
        s.normal = d4UnpackNormal(d4Sample(normal, uv45.xy).xy);
        s.emission = mat(EmissiveMultiplier) * glow * saturate(pow(facing, mat(FresnelPower)));
        s.coverage = 1.0;
        s.alpha = base.a;
        return s;
    }

    public static float4 translucency(D4Surface s, D4Interpolants i)
    {
        float4 sss = d4Sample(tex104, i.texcoord7().xy);
        return d4ThinTranslucency(true, sss.rgb * sss.w);
    }
};
