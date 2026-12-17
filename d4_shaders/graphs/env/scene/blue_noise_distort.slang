// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_basic_bluenoise_alphatest_distort`: the world-dyed surface on
// a UV a distortion map bends, its alpha eaten by the blue noise.

#include "prelude.slangh"

/// The albedo's UV: TEXCOORD7.zw doubled and scaled by the distortion at
/// TEXCOORD7.xy; the occlusion's sets and the dye's mask follow.
public struct DistortLayout : IPropLayout
{
    public static env::Uvs uvs(Interpolants i)
    {
        float4 uv = i.texcoord7();
        float2 d = (sampleMapWith(env::distortionMap, uvNoiseSampler, uv.xy).xy - 0.5) * mat(UVDistortionGlobalStrength) + 0.5;
        env::Uvs u;
        u.albedo = float2(uv.z * 2.0 * d.x, uv.w * 2.0 * d.y);
        split(i.texcoord8(), u.aoSecond, u.aoThird);
        u.dyeMask = i.texcoord9().xy;
        return u;
    }
}

/// The vertex fade weighs the coverage as EnvAlphaInfluence says.
public struct EnvSceneBlueNoiseDistort : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float noise = ditherNoise(i.position().xy);
        float threshold = ditherThreshold(i.position().xy);
        Surface s = env::standardSurface(DistortLayout.uvs(i), i, threshold);
        float alpha = saturate(mat(AlphaScalar) * s.alpha);
        float visible = s.coverage;
        s.emission = threshold <= 0.0 ? kGlowFloor : 0.0;
        s.coverage = lerp(visible, visible * alpha, mat(EnvAlphaInfluence));
        s.alpha = saturate(alpha + blueNoiseAlphaCut(noise));
        return s;
    }
};
