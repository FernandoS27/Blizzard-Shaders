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

#include "prelude.slangh"

namespace diablo4::display
{
/// BT.709 to BT.2020, a row per output channel.
static const float3 kBt2020Red = float3(0.6274, 0.3293, 0.0433);
static const float3 kBt2020Green = float3(0.0691, 0.9195, 0.0114);
static const float3 kBt2020Blue = float3(0.0164, 0.0880, 0.8956);
static const float3x3 kBt709ToBt2020 = float3x3(kBt2020Red, kBt2020Green, kBt2020Blue);
/// The aberration and its falloff's start count from this up.
static const float kMinAberration = 0.001;
/// The push is a tenth of the strength, towards the centre.
static const float kAberrationScale = -0.1;
/// The white level's peak never reaches 0.
static const float kPeakFloor = 0.001;
/// 2^-10, which keeps black's log finite in the table.
static const float kClutBlackFloor = 0.0009765625;
/// The blue noise's size in pixels, and the dither's steps (its amount is in 255ths).
static const float kBlueNoiseSize = 64.0;
static const float kDitherSteps = 255.0;

float2 ndcToUv(float2 ndc) { return ndc * 0.5 + 0.5; }

/// The lens's chromatic aberration: the scene and two taps pushed towards the
/// centre, half way and all the way, weighted per channel by rows 45..47 so
/// each channel lands at its own scale. The push is the offset from the centre
/// by its squared length; with a falloff start (46.w), each axis's offset
/// counts only past it.
float3 chromaticAberration(float2 uv, float3 scene, float strength)
{
    float2 ndc = toSigned(uv);
    float falloffStart = frame::aberrationFalloffStart();
    float2 direction = ndc;
    if (falloffStart >= kMinAberration)
    {
        float edge = 1.0 - falloffStart;
        float2 pastStart = saturate((abs(ndc) - falloffStart) / edge);
        direction = edge * float2(sign(ndc)) * pastStart;
    }
    float2 push = direction * (strength * kAberrationScale) * dot(ndc, ndc);
    float3 halfTap = pass1.Sample(passSampler2, ndcToUv(push * 0.5 + ndc)).rgb;
    float3 fullTap = pass1.Sample(passSampler2, ndcToUv(push + ndc)).rgb;

    float3 weightScene = frame::aberrationWeights(0), weightHalf = frame::aberrationWeights(1), weightFull = frame::aberrationWeights(2);
    float3 sum = weightScene * scene + weightHalf * halfTap + weightFull * fullTap;
    return sum / (weightScene + weightHalf + weightFull);
}

/// The bloom over the scene: added where the scene is under the white level;
/// past it, by how far past (`over`), blended in instead, the scene keeping
/// `preserve` of itself so a highlight keeps its colour through its glow. The
/// sums are in the order the game's compiler folded
/// `lerp(c + bloom, lerp(bloom, c, preserve), over)` to.
float3 addBloom(float3 c, float3 bloom, float over, float preserve)
{
    return ((bloom + c) - over * c) + (over * preserve) * (c - bloom);
}

/// The vignette's shade: 1 at its centre (gOther 2.xy), falling as a power
/// (2.w) of an ellipse's distance (2.z by the aspect 1.yz) to its colour (3.xyz).
float3 vignette(float2 uv)
{
    float2 d = (frame::vignetteScale() * frame::vignetteAspect()) * abs(uv - frame::vignetteCenter());
    float falloff = pow(saturate(1.0 - dot(d, d)), frame::vignettePower());
    return lerp(frame::vignetteColor(), 1.0, falloff);
}

/// A dither of ±`amount`/255: the 64² blue noise, its phase stepped by the
/// golden ratio each frame so it does not hold still.
float blueNoiseDither(float2 pixel, float amount)
{
    float noise = pass40.SampleLevel(passSampler1, pixel * (1.0 / kBlueNoiseSize), 0.0).x;
    float signedNoise = toSigned(frac(scene::frameCount() * kGoldenRatio + noise));
    return amount * (1.0 / kDitherSteps) * signedNoise;
}
} // namespace diablo4::display

[shader("fragment")]
public float4 display_map_ps_main(Interpolants i) : SV_Target
{
    float2 uv = i.texcoord0().xy;
    float exposure = pass15.Sample(passSampler0, uv).x;
    float4 scene = pass1.Sample(passSampler0, uv);

    float3 color = scene.rgb;
    float aberration = frame::aberration();
    if (aberration >= display::kMinAberration)
        color = display::chromaticAberration(uv, scene.rgb, aberration);

    float3 bloom = pass17.Sample(passSampler2, uv).rgb;
    float whiteLevel = frame::whiteLevel();
    float peak = max(max(color.r, color.g), color.b) * exposure + display::kPeakFloor;
    float over = saturate(1.0 - whiteLevel / peak);
    float3 exposed = display::addBloom(color, bloom, over, frame::bloomPreserve()) * exposure;

    // The table is indexed in BT.2020.
    float3 wide = mul(display::kBt709ToBt2020, exposed * display::vignette(uv));
    float3 graded = pass16.Sample(passSampler2, grading::clutCoordinate(wide + display::kClutBlackFloor)).rgb;

    return float4(graded + display::blueNoiseDither(i.position().xy, frame::ditherAmount()), scene.a);
}
