// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_gbuff_basic_emissive_p(l)using_vertAnim_vat_soft_body_deformation*`:
// the soft body's pulsing glow (two masks and the emissive map), no world dye,
// no hit flash, opaque; the emission goes unexposed.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// Where the pulsing soft body's maps read: each permutation packs its UV sets its own way.
public interface IPulseSoftSets
{
    static float2 albedo(D4Interpolants i);
    static float2 normal(D4Interpolants i);
    static float2 metal(D4Interpolants i);
    static float2 ao(D4Interpolants i);
    static float2 roughness(D4Interpolants i);
    /// tex12, tex19 and the emissive map (tex86).
    static float2 mask1(D4Interpolants i);
    static float2 mask2(D4Interpolants i);
    static float2 glow(D4Interpolants i);
}

/// The animated soft body: TEXCOORD9-12.
public struct PulseSoftAnimated : IPulseSoftSets
{
    static float2 albedo(D4Interpolants i) { return i.texcoord10().xy; }
    static float2 normal(D4Interpolants i) { return i.texcoord10().zw; }
    static float2 metal(D4Interpolants i) { return i.texcoord9().xy; }
    static float2 ao(D4Interpolants i) { return i.texcoord9().zw; }
    static float2 roughness(D4Interpolants i) { return i.texcoord12().zw; }
    static float2 mask1(D4Interpolants i) { return i.texcoord12().xy; }
    static float2 mask2(D4Interpolants i) { return i.texcoord11().xy; }
    static float2 glow(D4Interpolants i) { return i.texcoord11().zw; }
}

/// `_noAnim`: TEXCOORD8-11.
public struct PulseSoftStill : IPulseSoftSets
{
    static float2 albedo(D4Interpolants i) { return i.texcoord8().zw; }
    static float2 normal(D4Interpolants i) { return i.texcoord10().xy; }
    static float2 metal(D4Interpolants i) { return i.texcoord8().xy; }
    static float2 ao(D4Interpolants i) { return i.texcoord9().xy; }
    static float2 roughness(D4Interpolants i) { return i.texcoord11().zw; }
    static float2 mask1(D4Interpolants i) { return i.texcoord10().zw; }
    static float2 mask2(D4Interpolants i) { return i.texcoord9().zw; }
    static float2 glow(D4Interpolants i) { return i.texcoord11().xy; }
}

public struct EnvPropPulsingSoft<S : IPulseSoftSets> : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        // d4PulseWave with its speed taken first.
        float rate = mat(SpeedEmissivePulsing) * d4Time() * (d4FrostScroll() * 1.5 + 0.5);
        float wave = (mat(Max) - mat(Min)) * 0.5 * (cos(rate) + 1.0) + mat(Min);
        float m12 = d4Sample(tex12, S.mask1(i)).x;
        float mask1b = (1.0 - m12) * mat(EnvEmissiveMask1BInfluence) + m12;
        float noise = saturate(pow(mask1b * 2.0 * d4Sample(tex19, S.mask2(i)).x, mat(Power)));
        float glow = mat(EmissiveMultiplier) * (mat(EmissiveMin) + noise * wave) *
                     d4SharpenedMask(d4Sample(tex86, S.glow(i)).x);
        float lit = lerp(mat(EmissiveMultiplierNight), mat(EmissiveMultiplierDay), d4Wetness().x) * glow;
        float threshold = d4DitherThreshold(i.position().xy);

        D4Surface s;
        s.albedo = d4PulseColor(d4Sample(albedo, S.albedo(i)).rgb, wave, saturate(glow));
        s.roughness = d4RoughnessLerp(d4Sample(roughness, S.roughness(i)).x, mat(EnvRoughnessLerp));
        s.metal = saturate(d4Sample(metal, S.metal(i)).x * 1.20000005);
        s.ao = d4Sample(ao, S.ao(i)).x;
        s.normal = d4UnpackNormal(d4Sample(normal, S.normal(i)).xy);
        s.emission = lit > 0.00499999989 ? lit : (lit * 200.0 >= threshold ? 0.00499999989 : 0.0);
        s.coverage = d4DitherVisible(i, threshold);
        s.alpha = 1.0;
        return s;
    }
};
