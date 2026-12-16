// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `PostFX Build CLUT BT709`: the 64³ colour table DisplayMap looks a pixel up
// in. A texel is a colour on a log2 scale of 20 stops (grading::clutCoordinate); the
// table holds it graded, corrected for colour blindness, tone mapped onto 0..1
// and raised to the display's gamma.
//
// The game writes the table from a compute program into a storage volume. The
// engine target binds no storage volume, so it draws the same texels a slice at
// a time into a volume render target (build_clut_ps_main).

implementing d4_shaders;
using namespace diablo4;
// slangc loses grading's members from other files where a file opens it twice, as
// this one does under #if.
using namespace diablo4::grading;

#ifndef D4_T_clutGradingTo
#define D4_T_clutGradingTo t0
#endif
#ifndef D4_T_clutGradingFrom
#define D4_T_clutGradingFrom t1
#endif
#ifndef D4_S_clutSampler
#define D4_S_clutSampler s0
#endif
#ifndef D4_U_clut
#define D4_U_clut u0
#endif

/// The two grading tables, 3D lookups over the CLUT's own coordinate [inferred:
/// a blend from one area's grading to the next, gOther[0].z the way across].
#ifdef D4_VK_BINDINGS
[[vk::binding(D4_VK_T_clutGradingTo, 1)]]
#endif
Texture3D<float4> clutGradingTo : register(D4_T_clutGradingTo);
#ifdef D4_VK_BINDINGS
[[vk::binding(D4_VK_T_clutGradingFrom, 1)]]
#endif
Texture3D<float4> clutGradingFrom : register(D4_T_clutGradingFrom);
#ifdef D4_VK_BINDINGS
[[vk::binding(D4_VK_S_clutSampler, 2)]]
#endif
SamplerState clutSampler : register(D4_S_clutSampler);

namespace diablo4::grading
{
/// RGB to the LMS cone space the colour-blind simulation (gOther 18..20) works in, and back.
static const float3x3 kRgbToLms = float3x3(
    0.440859, 0.535341, 0.023815,
    0.162004, 0.758601, 0.079354,
    0.0,      0.025775, 0.973961);
static const float3x3 kLmsToRgb = float3x3(
     3.06418,  -2.16582,  0.101539,
    -0.656189,  1.78568, -0.129445,
     0.017366, -0.047257, 1.03016);

static const float3x3 kBt2020ToBt709 = float3x3(
     1.6605, -0.5877, -0.0728,
    -0.1246,  1.1330, -0.0084,
    -0.0182, -0.1006,  1.1187);

/// Where a linear colour sits in the CLUT and the grading tables: its log2 over
/// the 20 stops from 2^-10 to 2^10, onto 0..1.
public float3 clutCoordinate(float3 rgb)
{
    return saturate((log2(rgb) + 10.0) * 0.05);
}

/// Daltonization: what the deficiency hides (the colour less its simulation)
/// is shifted from red into green and blue and added back. The sums are in the
/// order the game's compiler folded `c + shift(c - simulated)` to.
float3 daltonize(float3 c, float3 simulated)
{
    float redShift = (c.r - simulated.r) * 0.7;
    return float3(c.r, (redShift - simulated.g) + c.g * 2.0, (redShift - simulated.b) + c.b * 2.0);
}

/// The tone curve's shoulder: the identity below the knee, then easing
/// exponentially onto 1 with the slope still 1 at the knee.
float toneShoulder(float x, float knee)
{
    float range = 1.0 - knee;
    float shoulder = (1.0 - exp(-(x - knee) / range)) * range + knee;
    return x < knee ? x : shoulder;
}

/// The shoulder taken per channel, which bleaches a bright colour, and on the
/// luma, which keeps its hue; `huePreserve` is the share of the second.
float3 toneMap(float3 c, float knee, float huePreserve)
{
    float luma = lumaRec709(c);
    float3 byLuma = (toneShoulder(luma, knee) / luma) * c;
    float3 byChannel = float3(toneShoulder(c.r, knee), toneShoulder(c.g, knee), toneShoulder(c.b, knee));
    return lerp(byChannel, byLuma, huePreserve);
}

/// The colour of one CLUT texel.
float3 clutTexel(uint3 texel)
{
    // The 64 texels span the 20 stops.
    float3 rgb = exp2(float3(texel) * (20.0 / 63.0) - 10.0);
    float3 coordinate = clutCoordinate(rgb);
    float3 from = clutGradingFrom.SampleLevel(clutSampler, coordinate, 0.0).rgb;
    float3 to = clutGradingTo.SampleLevel(clutSampler, coordinate, 0.0).rgb;
    float3 graded = lerp(from, to, gOther[0].z);

    float3x4 simulation = float3x4(gOther[18], gOther[19], gOther[20]);
    float3 simulated = mul(kLmsToRgb, mul(simulation, float4(mul(kRgbToLms, graded), 1.0)));
    float colorBlindStrength = gCommon[1].w;
    float3 corrected = lerp(graded, max(daltonize(graded, simulated), 0.0), colorBlindStrength);

    float brightness = gCommon[1].z;
    float3 display = max(mul(kBt2020ToBt709, corrected), 0.0) * brightness;
    float3 mapped = saturate(toneMap(display, gCommon[1].x, gCommon[1].y));
    // [inferred: the gamma slider; route B's 1 leaves the curve as it is]
    return pow(mapped, 2.0 - gCommon[0].w);
}
} // namespace diablo4::grading

#ifndef D4_TARGET_FLAKES

RWTexture3D<float4> clut : register(D4_U_clut);

[shader("compute")]
[numthreads(4, 4, 4)]
public void build_clut_cs_main(uint3 id : SV_DispatchThreadID)
{
    clut[id] = float4(grading::clutTexel(id), 1.0);
}

#else

namespace diablo4::grading
{
/// The slice the engine draws: its own row, which the game's program leaves unread.
uint clutSlice() { return uint(gCommon[79].x); }
} // namespace diablo4::grading

[shader("fragment")]
public float4 build_clut_ps_main(float4 position : SV_Position) : SV_Target
{
    return float4(grading::clutTexel(uint3(uint2(position.xy), grading::clutSlice())), 1.0);
}

#endif
