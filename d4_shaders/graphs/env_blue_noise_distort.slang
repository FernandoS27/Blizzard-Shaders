// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_basic_bluenoise_alphatest_distort`: the world-dyed surface on
// a UV a distortion map (tex105) bends, its alpha eaten by the blue noise.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// The albedo's UV: TEXCOORD7.zw doubled and scaled by the distortion at
/// TEXCOORD7.xy; the occlusion's sets and the dye's mask follow.
public struct PropSetsDistort : IPropSets
{
    static float4 set0(D4Interpolants i)
    {
        float4 uv = i.texcoord7();
        float2 d = (d4SampleWith(tex105, uvNoiseSampler, uv.xy).xy - 0.5) * mat(UVDistortionGlobalStrength) + 0.5;
        return float4(uv.z * 2.0 * d.x, uv.w * 2.0 * d.y, i.texcoord8().xy);
    }
    static float4 set1(D4Interpolants i) { return float4(i.texcoord8().zw, i.texcoord9().xy); }
    static float4 set2(D4Interpolants i) { return float4(0.0, 0.0, 0.0, 0.0); }
}

/// The vertex fade weighs the coverage as EnvAlphaInfluence says.
public struct EnvSceneBlueNoiseDistort : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float noise = d4DitherNoise(i.position().xy);
        float threshold = d4DitherThreshold(i.position().xy);
        D4Surface s = d4DyedSurface<PropSetsDistort>(i, threshold);
        float alpha = saturate(mat(AlphaScalar) * s.alpha);
        float visible = s.coverage;
        s.emission = threshold <= 0.0 ? 0.00499999989 : 0.0;
        s.coverage = lerp(visible, visible * alpha, mat(EnvAlphaInfluence));
        s.alpha = saturate(alpha + noise * -0.899999976 * mat(BluenoiseAlphaMult));
        return s;
    }
};
