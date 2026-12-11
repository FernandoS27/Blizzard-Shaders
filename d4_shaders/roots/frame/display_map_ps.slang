// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `PostFX ToneMap DisplayMap`: the HDR scene to the display. The lens's
// chromatic aberration, the bloom, the exposure and the vignette in linear
// light; then the colour table (build_clut.slang) grades and tone maps it, and
// a blue-noise dither breaks its banding.
//
// Its engine slots: 1 the scene, 15 the exposure (1x1), 17 the bloom, 16 the
// CLUT, 40 the blue noise.

implementing d4_shaders;

static const float3x3 kD4Bt709ToBt2020 = float3x3(
    0.6274, 0.3293, 0.0433,
    0.0691, 0.9195, 0.0114,
    0.0164, 0.0880, 0.8956);

float2 d4NdcToUv(float2 ndc) { return ndc * 0.5 + 0.5; }

/// The lens's chromatic aberration: the scene and two taps pushed towards the
/// centre, half way and all the way, weighted per channel by rows 45..47 so
/// each channel lands at its own scale. The push is the offset from the centre
/// by its squared length; with a falloff start (46.w), each axis's offset
/// counts only past it.
float3 d4ChromaticAberration(float2 uv, float3 scene, float strength)
{
    float2 ndc = uv * 2.0 - 1.0;
    float falloffStart = gCommon[46].w;
    float2 direction = ndc;
    if (falloffStart >= 0.001)
    {
        float edge = 1.0 - falloffStart;
        float2 pastStart = saturate((abs(ndc) - falloffStart) / edge);
        direction = edge * float2(sign(ndc)) * pastStart;
    }
    float2 push = direction * (strength * -0.1) * dot(ndc, ndc);
    float3 halfTap = pass1.Sample(passSampler2, d4NdcToUv(push * 0.5 + ndc)).rgb;
    float3 fullTap = pass1.Sample(passSampler2, d4NdcToUv(push + ndc)).rgb;

    float3 weightScene = gCommon[45].xyz, weightHalf = gCommon[46].xyz, weightFull = gCommon[47].xyz;
    float3 sum = weightScene * scene + weightHalf * halfTap + weightFull * fullTap;
    return sum / (weightScene + weightHalf + weightFull);
}

/// The bloom over the scene: added where the scene is under the white level;
/// past it, by how far past (`over`), blended in instead, the scene keeping
/// `preserve` of itself so a highlight keeps its colour through its glow. The
/// sums are in the order the game's compiler folded
/// `lerp(c + bloom, lerp(bloom, c, preserve), over)` to.
float3 d4AddBloom(float3 c, float3 bloom, float over, float preserve)
{
    return ((bloom + c) - over * c) + (over * preserve) * (c - bloom);
}

/// The vignette's shade: 1 at its centre (gOther 2.xy), falling as a power
/// (2.w) of an ellipse's distance (2.z by the aspect 1.yz) to its colour (3.xyz).
float3 d4Vignette(float2 uv)
{
    float2 d = (gOther[2].z * gOther[1].yz) * abs(uv - gOther[2].xy);
    float falloff = pow(saturate(1.0 - dot(d, d)), gOther[2].w);
    return lerp(gOther[3].xyz, 1.0, falloff);
}

/// A dither of ±`amount`/255: the 64² blue noise, its phase stepped by the
/// golden ratio each frame so it does not hold still.
float d4BlueNoiseDither(float2 pixel, float amount)
{
    float noise = pass40.SampleLevel(passSampler1, pixel * (1.0 / 64.0), 0.0).x;
    float signedNoise = frac(d4FrameCount() * 1.61803 + noise) * 2.0 - 1.0;
    return amount * (1.0 / 255.0) * signedNoise;
}

[shader("fragment")]
public float4 display_map_ps_main(D4Interpolants i) : SV_Target
{
    float2 uv = i.texcoord0().xy;
    float exposure = pass15.Sample(passSampler0, uv).x;
    float4 scene = pass1.Sample(passSampler0, uv);

    float3 color = scene.rgb;
    float aberration = gCommon[45].w;
    if (aberration >= 0.001)
        color = d4ChromaticAberration(uv, scene.rgb, aberration);

    float3 bloom = pass17.Sample(passSampler2, uv).rgb;
    float whiteLevel = gOther[1].w;
    float peak = max(max(color.r, color.g), color.b) * exposure + 0.001;
    float over = saturate(1.0 - whiteLevel / peak);
    float3 exposed = d4AddBloom(color, bloom, over, gCommon[1].z) * exposure;

    // The table is indexed in BT.2020; 2^-10 keeps black's log finite.
    float3 wide = mul(kD4Bt709ToBt2020, exposed * d4Vignette(uv));
    float3 graded = pass16.Sample(passSampler2, d4ClutCoordinate(wide + 0.0009765625)).rgb;

    return float4(graded + d4BlueNoiseDither(i.position().xy, gCommon[1].w), scene.a);
}
