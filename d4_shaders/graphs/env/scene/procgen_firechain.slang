// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `procgen_firechain_opaque`: two noises scrolled up a cylinder around the
// bounds (PropLiquidFill's projection), one warped by a third, read along a
// colour ramp for the albedo and lit at the rim, faded by the cylinder's radius
// and, where EnableOverrideFalloff says, by the depth.

#include "prelude.slangh"

/// The fire chain's sets: the object position, the depth's position (8.zw) and its
/// reference and the ring's scale (11), and the maps on 9 and 10.
struct FireChainUvs
{
    float3 objectPos;
    float2 depth, albedo, aoSecond, aoThird, ring;

    __init(Interpolants i)
    {
        objectPos = i.texcoord7().xyz;
        depth = i.texcoord8().zw;
        split(i.texcoord9(), albedo, aoSecond);
        aoThird = i.texcoord10().xy;
        ring = i.texcoord11().xy;
    }
};

public struct EnvProcgenFireChain : IGraph
{
    static const float kWarpStrength = 1.7;
    static const float kNoiseOffset = -0.85;
    static const float kRiseFirst = 0.3;
    static const float kRiseSecond = 0.2;
    static const float kSecondTiling = 3.0;
    static const float kRimPower = 1.75;
    static const float kGlowGain = 3.0;
    static const float kNoisePower = 1.5;
    /// The ramp's row, at its bottom.
    static const float kRampRow = 0.99;
    static const float kEmissionScale = 5.0;

    public static Surface evaluate(Interpolants i)
    {
        FireChainUvs at = FireChainUvs(i);
        float3 p = liquidAxes(at.objectPos);
        p = matOn(InvertCylindricalUVs) ? -p : p;
        float3 lo = liquidAxes(actor::boundsMin().xyz), hi = liquidAxes(actor::boundsMax().xyz);
        float2 cyl = liquidCylinderUv(p, lo, hi);
        float2 q = (p.xy - lo.xy) / (hi.xy - lo.xy) - 0.5;
        float time = scene::time();
        float2 warp = sampleMapWith(env::fireWarpMap, vfxNoiseSampler, cyl).xy * kWarpStrength;
        float2 noiseUv = float2(cyl.x * 2.0 + kNoiseOffset + warp.x, (cyl.y + time * kRiseFirst) * 2.0 + kNoiseOffset + warp.y);
        float noise = sampleMapWith(env::fireNoiseMap1, vfxNoiseSampler, noiseUv).x *
                      sampleMapWith(env::fireNoiseMap2, vfxNoiseSampler,
                                    float2(cyl.x * kSecondTiling, (cyl.y + time * kRiseSecond) * kSecondTiling)).x;

        float depth = (at.depth.x - at.ring.x) / at.depth.y * 0.5 + 0.5;
        float bias = 1.0 - mat(OverrideFalloffBias);
        float f = saturate((depth - bias) / ((1.0 - mat(OverrideFalloffHeight)) - bias));
        float falloff = matOn(EnableOverrideFalloff) ? saturate(1.0 - f * f * (3.0 - f * 2.0)) : 1.0; // formula
        float ring = saturate(((1.0 - sqrt(q.y * q.y + q.x * q.x)) * at.ring.y + -0.5) * 2.0);
        float opacity = saturate(mat(OverrideOpacity) * (1.0 - smoothCurve(ring)) * falloff);
        float nDotV = dot(normalize(normalize(-i.viewPosition())), normalize(i.viewNormal()));
        float rim = saturate(powExp2(1.0 - nDotV, kRimPower));
        float glow = saturate(rim * kGlowGain * powExp2(noise, kNoisePower));
        float2 uv = mat(StandardTextureUVType) == UvSet.First ? at.albedo : float2(0.0, 0.0);

        Surface s;
        s.albedo = sampleMapWith(env::fireRampMap, gradientSampler, float2(boostedMetal(noise), kRampRow)).xyz;
        s.roughness = roughnessLerp(sampleMap(roughness, uv).x, mat(EnvRoughnessLerp));
        s.metal = boostedMetal(sampleMap(metal, uv).x);
        s.ao = sampleMap(ao, env::occlusionUv(uv, at.aoThird, at.aoSecond)).x;
        s.normal = unpackNormal(sampleMap(normal, uv).xy);
        s.emission = saturate(glow * opacity) * kEmissionScale;
        s.coverage = ditherVisible(i, ditherThreshold(i.position().xy));
        s.alpha = sampleMap(albedo, at.albedo).w;
        return s;
    }
};
