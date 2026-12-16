// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_gbuff_basic_coinglow_vertAnim_vat_rigid_body_dynamic` and its
// `_noAnim` variant: the props' dyed surface and glow, and a glint where two
// noises, read around the object's bounds, meet a light from above.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

// The CBMatTex rows of the two glint noises' (tex98, tex99) transforms (the translator's, as read).
#ifndef D4_MATTEX_COIN_NOISE1
#define D4_MATTEX_COIN_NOISE1 0
#endif
#ifndef D4_MATTEX_COIN_NOISE2
#define D4_MATTEX_COIN_NOISE2 0
#endif

/// `_noAnim`: the albedo on TEXCOORD8, the occlusion's sets on 9.zw and 9.xy,
/// the dye's mask on 10.zw, the emissive map on 11.xy.
public struct PropSetsCoinStill : IPropSets
{
    static float4 set0(Interpolants i) { return float4(i.texcoord8().xy, i.texcoord9().xy); }
    static float4 set1(Interpolants i) { return float4(i.texcoord9().zw, i.texcoord10().zw); }
    static float4 set2(Interpolants i) { return i.texcoord11(); }
};

/// The vertex animation's sets push the maps up: the albedo on TEXCOORD11, the
/// occlusion's sets on 12.zw and 11.zw, the dye's mask on 14.xy, the emissive map on 13.zw.
public struct PropSetsCoinAnimated : IPropSets
{
    static float4 set0(Interpolants i) { return i.texcoord11(); }
    static float4 set1(Interpolants i) { return float4(i.texcoord12().zw, i.texcoord14().xy); }
    static float4 set2(Interpolants i) { return float4(i.texcoord13().zw, 0.0, 0.0); }
};

public struct EnvPropCoinGlow<S : IPropSets> : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float threshold = ditherThreshold(i.position().xy);
        Surface s = env::dyedSurface<S>(i, threshold);

        // The two noises around the bounds' z axis (TEXCOORD7 the object position).
        float3 f = (i.texcoord7().xyz - actor::boundsMin().xyz) / (actor::boundsMax().xyz - actor::boundsMin().xyz);
        float2 cyl = float2(angleTurns(f.y * 2.0 - 1.0, f.x * 2.0 - 1.0), 1.0 - f.z);
        float noise = pow(sampleMap(tex98, matTexTransform(D4_MATTEX_COIN_NOISE1, cyl)).x *
                          sampleMap(tex99, matTexTransform(D4_MATTEX_COIN_NOISE2, cyl)).x,
                          mat(NoiseMultiplyContrastFactor));
        float light = pow(dot(viewToWorld(tangentToView(s.normal, i)), float3(0.577350259, 0.577350259, -0.577350259)),
                          mat(FresnelPower));
        float glint = saturate(noise * mat(Noise2EmissiveMultiply) * mat(FresnelSlope) * light);
        float strength = mat(FresnelStrength) * 3.0;

        s.albedo = lerp(s.albedo, strength * s.albedo * mat(FresnelColor).xyz, glint);
        s.emission = max(glint * strength, env::propGlow(S.set2(i).xy, threshold));
        return s;
    }
};
