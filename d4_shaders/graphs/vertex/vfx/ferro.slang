// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The ferro fluid puddle's vertex half (P30, fork D): spikes pushed up out of the
// puddle's plane, read in polar coordinates about its centre, their normal from the
// spikes 0.1 along object x and y; the instanced root (roots/environment/instanced_vs)
// moves the vertex, the graph passes the distortion and the glow on to the pixel half.

#include "prelude.slangh"
__include "graphs/vertex/vfx/uvs";

namespace diablo4::vertex
{
/// How far along x and y the neighbour spikes sit that give the normal, and their
/// shifted centre (the shift by a half, plus that step).
static const float kSpikeStep = 0.1;
static const float kSpikeStepCentre = 0.6;
/// The side mask's bias under its width, the radial mask's falloff, and how
/// far the side mask bends the spikes.
static const float kSideMaskBias = -0.3;
static const float kRadialMaskPower = 4.0;
static const float kSideBend = 20.0;
} // namespace diablo4::vertex

/// The distance from the puddle's centre and the turn about it (0..1) of the shifted
/// object-space point (@p x, @p y).
[ForceInline]
float2 ferroPolar(float x, float y)
{
    float centredX = toSigned(x), centredY = toSigned(y);
    return float2(sqrt(centredX * centredX + centredY * centredY), angleTurns(centredY, centredX));
}

/// The spikes' UV at the point @p at: towards its polar form by Radial Move, scrolled by @p scroll.
[ForceInline]
float2 ferroUv(float2 at, float2 polar, float2 scroll)
{
    float move = mat(FerroFluidSpikeRadialMove);
    return float2(((polar.x - at.x) * move + at.x) + scroll.x, (scroll.y + at.y) + (polar.y - at.y) * move);
}

/// The spike at @p uv (its height before the masks), and the distortion texture 105 gives there.
[ForceInline]
float ferroSpike(float2 uv, float2 maskUv, out float2 dist)
{
    float2 distort = toSigned(vertex::distortionMap.SampleLevel(d4Sampler1, uvTransform(2, uv), 0.0).xy);
    dist = float2(mat(UVDistortion1UStrength) * distort.x, mat(UVDistortion1VStrength) * distort.y) *
           mat(UVDistortionGlobalStrength);
    float2 cell = toSigned(frac(mat(UVDistortionSpikeStrength) * dist +
                       float2(mat(FerroFluidSpikeDensityU) * uv.x, mat(FerroFluidSpikeDensityV) * uv.y)));
    float mask = vertex::maskMap.SampleLevel(d4Sampler0, mat(UVDistortionSpikeMaskStrength) * dist + maskUv, 0.0).x;
    float2 tip = pow(abs(cell), mat(FeroFluidSpikiness));
    return dot(tip, tip) * invertBy(mask, mat(FerroFluidSpikeMaskInvert));
}

/// The moved vertex, its normal (@p normal), sample 0's distortion and last frame's pose (@p last:
/// x and y moved, z the height alone, gathered in its own order). @p second: the graph's
/// pass, whose program gathers the first tangent's y differently.
[ForceInline]
float3 ferroSpikes(VertexIn v, bool second, out float3 normal, out float2 dist, out float3 last)
{
    float3 at = v.position().xyz;
    float2 uv0 = v.texcoord0().xy;
    float2 scroll = float2(scene::time() * mat(FerroFluidSpikeSpeedX), scene::time() * mat(FerroFluidSpikeSpeedY));
    float spike1Y = at.y + vertex::kSpikeStep, spike2X = at.x + vertex::kSpikeStep;
    float2 maskUv = uvTransform(4, uv0);
    float2 dist1, dist2;
    float spike0 = ferroSpike(ferroUv(at.xy, ferroPolar(at.x + 0.5, at.y + 0.5), scroll), maskUv, dist);
    float spike1 = ferroSpike(ferroUv(float2(at.x, spike1Y), ferroPolar(at.x + 0.5, at.y + vertex::kSpikeStepCentre), scroll), maskUv, dist1);
    float spike2 = ferroSpike(ferroUv(float2(spike2X, at.y), ferroPolar(at.x + vertex::kSpikeStepCentre, at.y + 0.5), scroll), maskUv, dist2);

    float2 inArea = (1.0 / mat(FerroFluidVertexAnimArea)) * (uv0 - 0.5);
    float2 centred = toSigned(uv0);
    float side = saturate(((mat(FerroFluidSpikeSideMask) + -1.0) + dot(centred, centred)) / (mat(FerroFluidSpikeSideMask) + vertex::kSideMaskBias));
    float radial = matOn(FerroFluidSpikeRadialMask) ? pow(saturate(1.0 - dot(inArea, inArea)), vertex::kRadialMaskPower) : 1.0;
    float bend = (side * vertex::kSideBend) * mat(FerroFluidSpikeSideScale) + mat(FerroFluidSpikeTopBend);
    float top = mat(FerroFluidSpikeTopScale);

    float height0 = (spike0 * radial) * top, height1 = (spike1 * radial) * top, height2 = (spike2 * radial) * top;
    float bendX = at.x * bend, bendY = at.y * bend;
    float3 p = float3(bendX * height0 + at.x, bendY * height0 + at.y, height0 + at.z);
    float deltaH1 = top * (radial * (spike1 - spike0)), deltaH2 = top * (radial * (spike2 - spike0));
    float tangent1Y = second ? (vertex::kSpikeStep - bendY * height0) + (spike1Y * bend) * height1 : ((spike1Y * bend) * height1 + spike1Y) - p.y;
    float3 crossN = cross(float3((vertex::kSpikeStep - bendX * height0) + (spike2X * bend) * height2, bendY * deltaH2, deltaH2),
                          float3(bendX * deltaH1, tangent1Y, deltaH1));
    normal = normalize(float(sign(crossN.z)) * crossN);
    float height = (spike0 * top) * radial;
    last = float3(bendX * height + at.x, bendY * height + at.y, height);
    return p;
}

/// `_fixed_Z`: the instance's offset along its z taken out of the vertex's z, Force Position Z put in.
[ForceInline]
float ferroUnlift(VertexIn v)
{
    float4 row0 = v.texcoord5(), row1 = v.texcoord6(), row2 = v.texcoord7();
    return (1.0 / sqrt(row0.z * row0.z + row1.z * row1.z + row2.z * row2.z)) * row2.w;
}

/// The spikes as the root's vertex animation; last frame's pose is this frame's height,
/// gathered in its own order.
public struct VfxFerroSpikes<let kFixedZ : int> : vertex::IAnim
{
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float2 dist;
        float3 before;
        float3 moved = ferroSpikes(v, false, normal, dist, before);
        if (last)
        {
            float z = v.position().z;
            position = float3(before.xy, kFixedZ != 0 ? ((z - ferroUnlift(v)) + before.z) + mat(ForcePositionZ) : before.z + z);
        }
        else
        {
            position = moved;
            if (kFixedZ != 0)
                position.z = (position.z - ferroUnlift(v)) + mat(ForcePositionZ);
        }
    }
};

/// `vfx_ferro_fluid_puddle*`: the instance's raw halves, kCount pairs from TEXCOORD8 (as
/// windNoisePair reads kUv1At and kUv1Of), then sample 0's distortion (xy), the glow, where
/// the spike's height (Emissive Height Min..Max, to Emissive Decay) leaves the fresnel (z),
/// and that height (w).
public struct VfxFerroUvs<let kFixedZ : int, let kCount : int, let kUv1At : int, let kUv1Of : int> : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        vfxSetColor(v, o);
        VfxActorInstance.raw(v, o);
        windNoisePairs(v, o, 8, kCount, kUv1At, kUv1Of);
        float3 n, last;
        float2 dist;
        float3 spiked = ferroSpikes(v, true, n, dist, last);
        float3 at = spiked;
        if (kFixedZ != 0)
            at.z = (spiked.z - ferroUnlift(v)) + mat(ForcePositionZ);
        float facing = vfxVertexFacing(VfxActorInstance.world(v), at, n);
        float rise = pow(saturate((spiked.z - mat(FerroFluidEmissiveHeightMax)) /
                                  (mat(FerroFluidEmissiveHeightMin) - mat(FerroFluidEmissiveHeightMax))),
                         mat(FerroFluidEmissiveDecay));
        o.setTexcoord(8 + (kCount + 1) / 2,
                       float4(dist, saturate(1.0 - rise) * saturate(pow(facing, mat(FerroFluidEmissiveFresnelPower))), rise));
    }
};
