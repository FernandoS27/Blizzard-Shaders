// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_gsoft_basic_vertanim_pulseVertically`: the pulse's wave pushing the
// surface along its normal where the pixel half's vertical band passes.

#include "prelude.slangh"
__include "graphs/env/emissive/pulse_vertical";

namespace diablo4::vertex
{
/// The wave's phase per unit away from the pulse's centre.
static const float kSweptPulseDistanceRate = 6.5;
} // namespace diablo4::vertex

/// VertexPulse with the band (on the raw object position) in the vertex colour's place:
/// it offsets the wave's time and masks it; the distance fade is always on.
public struct VertexPulseVertical : vertex::IAnim
{
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float band = env::verticalPulse(v.position());
        float3 fromCentre = position - float3(mat(LocalOffsetX), mat(LocalOffsetY), mat(LocalOffsetZ));
        float dist = sqrt((fromCentre.y * fromCentre.y + fromCentre.z * fromCentre.z) + fromCentre.x * fromCentre.x);
        float t = scene::time() + mat(EnvVertexOffsetMultiplier) * band;
        float wave = cos(t * mat(VertexAnimationPulseRate) - dist * vertex::kSweptPulseDistanceRate) * vertex::kPulseWaveDepth +
                     vertex::kPulseWaveBias;
        float push = wave * mat(VertexAnimationPulseAmplitude);
        float fade = saturate(dist * vertex::kPulseInvFadeDistance) * band;
        position = float3((push * normal.x) * fade, (push * normal.y) * fade, (push * normal.z) * fade) + position;
    }
};
