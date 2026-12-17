// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_gbuff_basic_emissive_p(l)using_vertAnim_vat_soft_body_deformation*`:
// the soft body's pulsing glow (two masks and the emissive map), no world dye,
// no hit flash, opaque; the emission goes unexposed.

#include "prelude.slangh"
__include "graphs/env/emissive/emissive";

/// The pulsing soft body's maps; each permutation packs them its own way.
public struct PulseSoftUvs
{
    public float2 albedo, normal, metal, ao, roughness;
    /// The second mask (emissiveMask2Map), the burn (burnMap) and the emissive map.
    public float2 mask1, mask2, glow;

    /// The animated soft body: TEXCOORD9-12.
    public static PulseSoftUvs animated(Interpolants i)
    {
        PulseSoftUvs u;
        split(i.texcoord9(), u.metal, u.ao);
        split(i.texcoord10(), u.albedo, u.normal);
        split(i.texcoord11(), u.mask2, u.glow);
        split(i.texcoord12(), u.mask1, u.roughness);
        return u;
    }

    /// `_noAnim`: TEXCOORD8-11.
    public static PulseSoftUvs still(Interpolants i)
    {
        PulseSoftUvs u;
        split(i.texcoord8(), u.metal, u.albedo);
        split(i.texcoord9(), u.ao, u.mask2);
        split(i.texcoord10(), u.normal, u.mask1);
        split(i.texcoord11(), u.glow, u.roughness);
        return u;
    }
};

public interface IPulseSoftSets
{
    static PulseSoftUvs uvs(Interpolants i);
}

public struct PulseSoftAnimated : IPulseSoftSets
{
    public static PulseSoftUvs uvs(Interpolants i) { return PulseSoftUvs.animated(i); }
}

public struct PulseSoftStill : IPulseSoftSets
{
    public static PulseSoftUvs uvs(Interpolants i) { return PulseSoftUvs.still(i); }
}

public struct EnvPropPulsingSoft<S : IPulseSoftSets> : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        PulseSoftUvs uv = S.uvs(i);
        // env::pulseWave with its speed taken first.
        float rate = mat(SpeedEmissivePulsing) * scene::time() * (actor::frostScroll() * env::kPulseSeedRate + 0.5);
        float wave = (mat(Max) - mat(Min)) * 0.5 * (cos(rate) + 1.0) + mat(Min);
        float m12 = sampleMap(env::emissiveMask2Map, uv.mask1).x;
        float mask1b = (1.0 - m12) * mat(EnvEmissiveMask1BInfluence) + m12;
        float noise = saturate(pow(mask1b * 2.0 * sampleMap(env::burnMap, uv.mask2).x, mat(Power)));
        float glow = mat(EmissiveMultiplier) * (mat(EmissiveMin) + noise * wave) *
                     env::sharpenedMask(sampleMap(emissiveMaskMap, uv.glow).x);
        float lit = dayNightEmissive() * glow;
        float threshold = ditherThreshold(i.position().xy);

        Surface s;
        s.albedo = env::pulseColor(sampleMap(albedo, uv.albedo).rgb, wave, saturate(glow));
        s.roughness = roughnessLerp(sampleMap(roughness, uv.roughness).x, mat(EnvRoughnessLerp));
        s.metal = boostedMetal(sampleMap(metal, uv.metal).x);
        s.ao = sampleMap(ao, uv.ao).x;
        s.normal = unpackNormal(sampleMap(normal, uv.normal).xy);
        s.emission = ditheredGlow(lit, threshold);
        s.coverage = ditherVisible(i, threshold);
        s.alpha = 1.0;
        return s;
    }
};
