// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_gbuff_basic_coinglow_vertAnim_vat_rigid_body_dynamic` and its
// `_noAnim` variant: the props' dyed surface and glow, and a glint where two
// noises, read around the object's bounds, meet a light from above.

#include "prelude.slangh"

/// `_noAnim`: the albedo on TEXCOORD8.xy, the occlusion's sets on 9.xy and 9.zw,
/// the dye's mask on 10.zw, the emissive map on 11.xy.
public struct PropLayoutCoinStill : IPropLayout
{
    public static env::Uvs uvs(Interpolants i)
    {
        env::Uvs u;
        u.albedo = i.texcoord8().xy;
        split(i.texcoord9(), u.aoSecond, u.aoThird);
        u.dyeMask = i.texcoord10().zw;
        u.emissive = i.texcoord11().xy;
        return u;
    }
};

/// The vertex animation's sets push the maps up: the albedo on TEXCOORD11.xy, the
/// occlusion's sets on 11.zw and 12.zw, the dye's mask on 14.xy, the emissive map on 13.zw.
public struct PropLayoutCoinAnimated : IPropLayout
{
    public static env::Uvs uvs(Interpolants i)
    {
        env::Uvs u;
        split(i.texcoord11(), u.albedo, u.aoSecond);
        u.aoThird = i.texcoord12().zw;
        u.dyeMask = i.texcoord14().xy;
        u.emissive = i.texcoord13().zw;
        return u;
    }
};

public struct EnvPropCoinGlow<S : IPropLayout> : IGraph
{
    /// The light the glint faces, down the diagonal.
    static const float kDiagonal = 0.57735026;
    static const float kFresnelGain = 3.0;

    public static Surface evaluate(Interpolants i)
    {
        float threshold = ditherThreshold(i.position().xy);
        Surface s = env::standardSurface(S.uvs(i), i, threshold);

        // The two noises around the bounds' z axis (TEXCOORD7 the object position).
        float2 cyl = env::boundsCylinder(ObjectLayout.objectPos(i).xyz);
        float noise = pow(sampleMap(env::coinNoiseMap1, matTexTransform(D4_MATTEX_COIN_NOISE1, cyl)).x *
                          sampleMap(env::coinNoiseMap2, matTexTransform(D4_MATTEX_COIN_NOISE2, cyl)).x,
                          mat(NoiseMultiplyContrastFactor));
        float light = pow(dot(viewToWorld(tangentToView(s.normal, i)), float3(kDiagonal, kDiagonal, -kDiagonal)),
                          mat(FresnelPower));
        float glint = saturate(noise * mat(Noise2EmissiveMultiply) * mat(FresnelSlope) * light);
        float strength = mat(FresnelStrength) * kFresnelGain;

        s.albedo = lerp(s.albedo, strength * s.albedo * mat(FresnelColor).xyz, glint);
        s.emission = max(glint * strength, env::propGlow(S.uvs(i).emissive, threshold));
        return s;
    }
};
