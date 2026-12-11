// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `actor_opaque_pbr_doublesided`: actor_opaque_pbr's maps under an older hit
// flash, two powers of the vertex normal's rim: one fades the flash's colour
// in, the other the tint out; the flash's colour also glows.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

public struct EnvActorPbrTwoSided : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float4 uv01 = i.texcoord7(), uv23 = i.texcoord8(), uv45 = i.texcoord9();
        float rim = abs(dot(normalize(-i.viewPosition()), i.viewNormal()));
        float3 flash = d4HitFlashColor() * (1.0 - saturate(pow(rim, mat(HitflashAddPower))));
        float3 tint = saturate(d4HitFlashTint() + saturate(pow(rim, mat(HitflashMultPower))));
        float4 base = d4Sample(albedo, uv01.zw);

        D4Surface s;
        s.albedo = clamp(mat(ColorIntensity), 1.0, 100.0) * (tint * base.rgb + flash);
        s.roughness = d4Sample(roughness, uv45.zw).x;
        s.metal = d4Sample(metal, uv01.xy).x;
        s.ao = d4Sample(ao, uv23.xy).x;
        s.normal = d4UnpackNormal(d4Sample(normal, uv23.zw).xy);
        s.emission = d4Sample(tex86, uv45.xy).x * mat(EmissiveMultiplier) + ((flash.y * 5.0 + flash.z) + flash.x * 2.0) * 0.125;
        s.coverage = d4DitherVisible(i, d4DitherThreshold(i.position().xy));
        s.alpha = base.a;
        return s;
    }
};
