// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Andariel's two-sided actor (`actor_2sided_alphatest_pbr_Andariel`):
// actor_opaque_pbr's hit flash on a tinted colour, cut by a dissolve and by a
// fade that runs down the colour's V, roughened by a hash of its U.

#include "prelude.slangh"

namespace diablo4::env
{
/// The fade's bands along the albedo's U (and one over them), and its gain.
static const float kAndarielFadeBands = 600.0, kAndarielFadeBandWidth = 0.0016666667, kAndarielFadeGain = 0.6;
/// The normal map's raw texel: its scale and offset (the offset also scales z); the glow's power.
static const float kAndarielTexelScale = 10.0, kAndarielTexelOffset = 5.0, kAndarielGlowPower = 4.0;

/// The fade the Andariel programs cut by: down the albedo's V, broken by a hash of its U, dithered.
float andarielFade(float2 albedoUv, Interpolants i)
{
    return saturate(((1.0 - albedoUv.y) + hash(floor(albedoUv.x * kAndarielFadeBands) * kAndarielFadeBandWidth) +
                     ditherNoise(i.position().xy)) * kAndarielFadeGain);
}

/// The normal from the map's raw @p texel and its unpacked @p n.
float3 andarielNormal(float4 texel, float3 n)
{
    return float3((texel.x * kAndarielTexelScale - kAndarielTexelOffset) * n.x,
                  (texel.y * kAndarielTexelScale - kAndarielTexelOffset) * n.y, n.z * n.z * kAndarielTexelOffset);
}

/// The emissive map's glow, raised to a power and unexposed.
float andarielGlow(float2 uv) { return powExp2(sampleMap(emissiveMaskMap, uv).x, kAndarielGlowPower) / viewExposure(); }
} // namespace diablo4::env

public struct EnvActorAndariel : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        ActorPbrUvs uv = ActorPbrUvs.andariel(i);
        float3 n = i.viewNormal();
        float3 rim = n - mat(HitFlashNormalMapInfluence) * n;
        float fresnel = saturate(pow(abs(dot(normalize(-i.viewPosition()), rim)), mat(HitFlashFresnelPower)) *
                                 mat(HitFlashFresnelSlope));
        env::PropHitFlash hit = env::propHitFlashAt(fresnel);
        float4 base = sampleMap(albedo, uv.albedo);
        float3 flashColor = matOn(ColorHitflashEnabled) ? actor::hitFlashColor() : float3(0.0, 0.0, 0.0);

        float fade = env::andarielFade(uv.albedo, i);
        float dissolve = saturate(toSigned(mat(AlphaDissolve)) + sampleMap(actor::dissolveSwipeMap, uv.dissolve).x);
        float cut = base.a * fade * dissolve;

        float4 t = sampleMap(normal, uv.normal);
        float3 tn = unpackNormal(t.xy);

        Surface s;
        s.albedo = lerp(mat(Color).xyz * base.rgb * hit.tint, flashColor, saturate(hit.strength));
        s.roughness = sampleMap(roughness, uv.roughness).x;
        s.metal = sampleMap(metal, uv.metal).x;
        s.ao = 1.0;
        s.normal = env::andarielNormal(t, tn);
        s.emission = env::andarielGlow(uv.emissive);
        s.coverage = cut * i.color0().x >= ditherThreshold(i.position().xy) ? 1.0 : 0.0;
        s.alpha = cut;
        return s;
    }
};
