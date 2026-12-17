// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `Remesh_water`: the distant stand-in's water.

#include "prelude.slangh"
__include "graphs/env/scene/remesh";

namespace diablo4::env
{

/// The engine's sine and cosine: the angle wrapped into -pi..pi, then Taylor
/// series to x^7 and x^6.
/// The Taylor series' 1/n!.
static const float kInvFact3 = 0.16666667;
static const float kInvFact4 = 0.041666668;
static const float kInvFact5 = 0.008333334;
static const float kInvFact6 = 0.0013888889;
static const float kInvFact7 = 0.0001984127;

void taylorSinCos(float4 angle, out float4 sine, out float4 cosine)
{
    float4 x = frac(angle * kInvTwoPi) * kTwoPi + -kPi;
    float4 x2 = x * x;
    float4 x3 = x2 * x;
    float4 x4 = x2 * x2;
    sine = x - x3 * kInvFact3 + x2 * kInvFact5 * x3 - x3 * kInvFact7 * x4;
    cosine = 1.0 - x2 * 0.5 + x4 * kInvFact4 - x3 * x3 * kInvFact6;
}
} // namespace diablo4::env

/// The albedo over a world-space wave normal, laid on by the albedo's alpha;
/// a fixed roughness and RT2's water flags.
public struct EnvRemeshWater : IViewGraph
{
    static const float kWaterRoughness = 0.15;
    /// 5/255: the packed byte's specular.
    static const float kWaterSpecular = 0.019607844;

    public static Surface evaluate(Interpolants i)
    {
        float2 world = worldPosition(i).xy;
        float4 base = sampleMap(albedo, RemeshLayout.albedo(i));

        env::WaterWaves w = env::waterWaves();
        float4 s, c;
        env::taylorSinCos(w.phase + kPi + (w.dirX * world.x + w.dirY * world.y) * w.wavenumber, s, c);
        float4 a = clamp(w.steepness, 0.0, 1.0) * w.amplitude;
        float4 as = a * s, ac = a * c;
        float3 waves = float3(dot(ac, -(w.dirX * w.wavenumber)), dot(ac, -(w.dirY * w.wavenumber)),
                              dot(as, w.wavenumber * -0.5) + 1.0);
        float3 worldNormal = viewToWorld(i.viewNormal());

        Surface o;
        o.albedo = base.rgb;
        o.roughness = kWaterRoughness;
        o.metal = kWaterSpecular;
        o.ao = 1.0;
        o.normal = mul((float3x3)scene::view(), (waves - worldNormal) * base.a + worldNormal);
        o.emission = 0.0;
        o.coverage = 1.0;
        o.alpha = 1.0;
        return o;
    }
};
