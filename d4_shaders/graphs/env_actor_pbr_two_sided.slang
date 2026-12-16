// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `actor_opaque_pbr_doublesided`: actor_opaque_pbr's maps under an older hit
// flash, two powers of the vertex normal's rim: one fades the flash's colour
// in, the other the tint out; the flash's colour also glows.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

public struct EnvActorPbrTwoSided : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float4 uv01 = i.texcoord7(), uv23 = i.texcoord8(), uv45 = i.texcoord9();
        float rim = abs(dot(normalize(-i.viewPosition()), i.viewNormal()));
        float3 flash = actor::hitFlashColor() * (1.0 - saturate(pow(rim, mat(HitflashAddPower))));
        float3 tint = saturate(actor::hitFlashTint() + saturate(pow(rim, mat(HitflashMultPower))));
        float4 base = sampleMap(albedo, uv01.zw);

        Surface s;
        s.albedo = clamp(mat(ColorIntensity), 1.0, 100.0) * (tint * base.rgb + flash);
        s.roughness = sampleMap(roughness, uv45.zw).x;
        s.metal = sampleMap(metal, uv01.xy).x;
        s.ao = sampleMap(ao, uv23.xy).x;
        s.normal = unpackNormal(sampleMap(normal, uv23.zw).xy);
        s.emission = sampleMap(tex86, uv45.xy).x * mat(EmissiveMultiplier) + ((flash.y * 5.0 + flash.z) + flash.x * 2.0) * 0.125;
        s.coverage = ditherVisible(i, ditherThreshold(i.position().xy));
        s.alpha = base.a;
        return s;
    }
};
