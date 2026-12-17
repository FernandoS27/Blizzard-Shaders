// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `actor_opaque_pbr_doublesided`: actor_opaque_pbr's maps under an older hit
// flash, two powers of the vertex normal's rim: one fades the flash's colour
// in, the other the tint out; the flash's colour also glows.

#include "prelude.slangh"

public struct EnvActorPbrTwoSided : IGraph
{
    /// The flash colour's glow: green and red weighted against blue, then scaled.
    static const float kFlashGreen = 5.0, kFlashGlow = 0.125;

    public static Surface evaluate(Interpolants i)
    {
        ActorPbrUvs uv = ActorPbrUvs.standard(i);
        float rim = abs(dot(normalize(-i.viewPosition()), i.viewNormal()));
        float3 flash = actor::hitFlashColor() * (1.0 - saturate(pow(rim, mat(HitflashAddPower))));
        float3 tint = saturate(actor::hitFlashTint() + saturate(pow(rim, mat(HitflashMultPower))));
        float4 base = sampleMap(albedo, uv.albedo);

        Surface s;
        s.albedo = clamp(mat(ColorIntensity), 1.0, env::kActorPbrMaxIntensity) * (tint * base.rgb + flash);
        s.roughness = sampleMap(roughness, uv.roughness).x;
        s.metal = sampleMap(metal, uv.metal).x;
        s.ao = sampleMap(ao, uv.ao).x;
        s.normal = unpackNormal(sampleMap(normal, uv.normal).xy);
        s.emission = sampleMap(emissiveMaskMap, uv.emissive).x * mat(EmissiveMultiplier) + ((flash.y * kFlashGreen + flash.z) + flash.x * 2.0) * kFlashGlow;
        s.coverage = ditherVisible(i, ditherThreshold(i.position().xy));
        s.alpha = base.a;
        return s;
    }
};
