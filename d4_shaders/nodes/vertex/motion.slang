// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Last frame's time, a turn about an axis, the vertex rig's pivots and the pulse:
// the actors' vertex motion that the props' motion and the wind noise reuse.

#include "prelude.slangh"

namespace diablo4::vertex
{
/// The vertex rig's levels: their rows from the top.
static const float kRigLevel3Row = 2.5;
static const float kRigLevel2Row = 1.5;
static const float kRigLevel1Row = 0.5;

/// The pulse's rate and amplitude where the vertex colour scales them (a span over
/// a floor), its fade over three units, its strength with no fade, and its wave.
static const float kPulseRateSpan = 1.5;
static const float kPulseRateFloor = 0.5;
static const float kPulseAmplitudeSpan = 1.75;
static const float kPulseAmplitudeFloor = 0.25;
static const float kPulseInvFadeDistance = 0.33333334;
static const float kPulseUnfaded = 0.14;
static const float kPulseWaveDepth = 0.25;
static const float kPulseWaveBias = 0.245;

/// Last frame's time: CBStatic 1.y [inferred: the frame's time step] back from
/// scene::time(), not before 0.
float lastFrameTime() { return max(scene::time() - scene::deltaTime(), 0.0); }

/// A turn by @p angle about @p axis through @p pivot (a level of the vertex rig).
struct AxisTurn
{
    float3 pivot;
    float3 axis;
    float c, s;

    /// @p position moved by the turn, weighted by @p mask.
    float3 move(float3 position, float mask)
    {
        return mask * this.delta(position) + position;
    }

    float3 delta(float3 position)
    {
        float3 arm = position - pivot;
        float axial = dot(arm, axis);
        return (((pivot - position) + c * arm) + s * cross(axis, arm)) + (axial * axis) * (1.0 - c);
    }

    /// How far a direction moves when turned (the pivot plays no part).
    float3 spin(float3 direction)
    {
        float axial = dot(direction, axis);
        return ((c * direction - direction) + s * cross(axis, direction)) + (axial * axis) * (1.0 - c);
    }

    /// A normal turned the same way, weighted by @p mask.
    float3 turn(float3 normal, float mask)
    {
        return this.spin(normal) * mask + normal;
    }
};

[ForceInline]
AxisTurn axisTurn(float3 pivot, float3 axis, float angle)
{
    AxisTurn o;
    o.pivot = pivot;
    o.axis = axis;
    o.c = cos(angle);
    o.s = sin(angle);
    return o;
}

/// The pivot of the level @p row rows from the top (2.5, 1.5, 0.5), and its phase in w.
[ForceInline]
float4 vrigPivot(float u, float row, float rows)
{
    return rigPivotMap.SampleLevel(d4Sampler1, float2(u, row / rows), 1.0);
}

/// The rig's rows: texture 45's height, less one.
[ForceInline]
float vrigRows()
{
    uint width, height;
    rigRowsMap.GetDimensions(width, height);
    return float(int(height)) - 1.0;
}

float envLength(float3 delta) { return sqrt(delta.x * delta.x + delta.y * delta.y + delta.z * delta.z); }

/// VertexPulse's push of the vertex at @p position along @p normal (`hero_opaque_colorNoise_emissive_vertanim_pulse`
/// carries it to the pixel half too).
[ForceInline]
float3 pulseOffset(VertexIn v, float3 position, float3 normal)
{
    float4 color = v.color0();
    float3 toCentre = float3(mat(LocalOffsetX), mat(LocalOffsetY), mat(LocalOffsetZ)) - position;
    float dist = sqrt((toCentre.y * toCentre.y + toCentre.z * toCentre.z) + toCentre.x * toCentre.x);
    float rate = matOn(UseVertexColorB) ? min(max(color.z, 0.0), 1.0) * kPulseRateSpan + kPulseRateFloor : 1.0;
    float t = scene::time() + mat(EnvVertexOffsetMultiplier) * color.x;
    float phase = (mat(VertexAnimationPulseRate) * t) * rate - mat(VertexAnimationPulseDistanceOffsetMultiplier) * dist;
    float amplitude = (matOn(UseVertexColorG) ? min(max(color.y, 0.0), 1.0) * kPulseAmplitudeSpan + kPulseAmplitudeFloor : 1.0) *
                      mat(VertexAnimationPulseAmplitude);
    float mask = (matOn(VertAnimDistanceMask) ? saturate(dist * kPulseInvFadeDistance) : kPulseUnfaded) * color.w;
    float wave = cos(phase) * kPulseWaveDepth + kPulseWaveBias;
    return float3(((wave * normal.x) * amplitude) * mask, ((wave * normal.y) * amplitude) * mask, ((wave * normal.z) * amplitude) * mask);
}
} // namespace diablo4::vertex

/// `item_opaque_vertanim_pulse`: a wave runs out from a point local to the
/// item and pushes the surface along its normal. The vertex colour offsets the
/// wave's time (red), scales its amplitude (green) and its rate (blue), and
/// masks it (alpha); the distance mask fades it in over three units.
public struct VertexPulse : vertex::IAnim
{
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        position = vertex::pulseOffset(v, position, normal) + position;
    }
};
