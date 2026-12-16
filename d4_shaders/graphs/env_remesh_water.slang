// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `Remesh_water`: the distant stand-in's water.

implementing d4_shaders;

/// The pass's four Gerstner waves, one per lane of CBOther 30..35.
struct D4WaterWaves
{
    float4 phase, amplitude, wavenumber, steepness, dirX, dirY;
}

D4WaterWaves d4WaterWaves()
{
    D4WaterWaves w;
    w.phase = gOther[30];
    w.amplitude = gOther[31];
    w.wavenumber = gOther[32];
    w.steepness = gOther[33];
    w.dirX = gOther[34];
    w.dirY = gOther[35];
    return w;
}

/// The engine's sine and cosine: the angle wrapped into -pi..pi, then Taylor
/// series to x^7 and x^6.
void d4TaylorSinCos(float4 angle, out float4 sine, out float4 cosine)
{
    float4 x = frac(angle * kD4InvTwoPi) * kD4TwoPi + -kD4Pi;
    float4 x2 = x * x;
    float4 x3 = x2 * x;
    float4 x4 = x2 * x2;
    sine = x - x3 * 0.166666672 + x2 * 0.00833333377 * x3 - x3 * 0.000198412701 * x4;
    cosine = 1.0 - x2 * 0.5 + x4 * 0.0416666679 - x3 * x3 * 0.00138888892;
}

/// The albedo over a world-space wave normal, laid on by the albedo's alpha;
/// a fixed roughness and RT2's water flags.
public struct EnvRemeshWater : ID4ViewGraph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float2 world = mul(d4InverseView(), float4(i.viewPosition(), 1.0)).xy;
        float4 base = d4Sample(albedo, i.texcoord7().xy);

        D4WaterWaves w = d4WaterWaves();
        float4 s, c;
        d4TaylorSinCos(w.phase + kD4Pi + (w.dirX * world.x + w.dirY * world.y) * w.wavenumber, s, c);
        float4 a = clamp(w.steepness, 0.0, 1.0) * w.amplitude;
        float4 as = a * s, ac = a * c;
        float3 waves = float3(dot(ac, -(w.dirX * w.wavenumber)), dot(ac, -(w.dirY * w.wavenumber)),
                              dot(as, w.wavenumber * -0.5) + 1.0);
        float3 worldNormal = mul((float3x3)d4InverseView(), i.viewNormal());

        D4Surface o;
        o.albedo = base.rgb;
        o.roughness = 0.150000006;
        o.metal = 0.0196078438;
        o.ao = 1.0;
        o.normal = mul((float3x3)d4View(), (waves - worldNormal) * base.a + worldNormal);
        o.emission = 0.0;
        o.coverage = 1.0;
        o.alpha = 1.0;
        return o;
    }
};
