// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The ferro fluid puddle's vertex half (P30, fork D): spikes pushed up out of the
// puddle's plane, read in polar coordinates about its centre, their normal from the
// spikes 0.1 along object x and y; the instanced root (roots/environment/instanced_vs)
// moves the vertex, the graph passes the distortion and the glow on to the pixel half.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// The distance from the puddle's centre and the turn about it (0..1) of the shifted
/// object-space point (@p x, @p y).
[ForceInline]
float2 ferroPolar(float x, float y)
{
    float c = x * 2.0 - 1.0, d = y * 2.0 - 1.0;
    return float2(sqrt(c * c + d * d), atan2(d, c) * 0.159154937 + 0.5);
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
    float2 s = tex105.SampleLevel(d4Sampler1, d4UvTransform(2, uv), 0.0).xy * 2.0 - 1.0;
    dist = float2(mat(UVDistortion1UStrength) * s.x, mat(UVDistortion1VStrength) * s.y) *
           mat(UVDistortionGlobalStrength);
    float2 cell = frac(mat(UVDistortionSpikeStrength) * dist +
                       float2(mat(FerroFluidSpikeDensityU) * uv.x, mat(FerroFluidSpikeDensityV) * uv.y)) * 2.0 - 1.0;
    float m = tex108.SampleLevel(d4Sampler0, mat(UVDistortionSpikeMaskStrength) * dist + maskUv, 0.0).x;
    float2 tip = pow(abs(cell), mat(FeroFluidSpikiness));
    return dot(tip, tip) * (mat(FerroFluidSpikeMaskInvert) * (m * -2.0 + 1.0) + m);
}

/// The moved vertex, its normal (@p n), sample 0's distortion and last frame's pose (@p last:
/// x and y moved, z the height alone, gathered in its own order). @p second: the graph's
/// pass, whose program gathers the first tangent's y differently.
[ForceInline]
float3 ferroSpikes(D4VertexIn v, bool second, out float3 n, out float2 dist, out float3 last)
{
    float3 at = v.position().xyz;
    float2 uv0 = v.texcoord0().xy;
    float2 scroll = float2(d4Time() * mat(FerroFluidSpikeSpeedX), d4Time() * mat(FerroFluidSpikeSpeedY));
    float y1 = at.y + 0.1, x2 = at.x + 0.1;
    float2 maskUv = d4UvTransform(4, uv0);
    float2 dist1, dist2;
    float s0 = ferroSpike(ferroUv(at.xy, ferroPolar(at.x + 0.5, at.y + 0.5), scroll), maskUv, dist);
    float s1 = ferroSpike(ferroUv(float2(at.x, y1), ferroPolar(at.x + 0.5, at.y + 0.6), scroll), maskUv, dist1);
    float s2 = ferroSpike(ferroUv(float2(x2, at.y), ferroPolar(at.x + 0.6, at.y + 0.5), scroll), maskUv, dist2);

    float2 a = (1.0 / mat(FerroFluidVertexAnimArea)) * (uv0 - 0.5);
    float2 e = uv0 * 2.0 - 1.0;
    float side = saturate(((mat(FerroFluidSpikeSideMask) + -1.0) + dot(e, e)) / (mat(FerroFluidSpikeSideMask) + -0.3));
    float radial = mat(FerroFluidSpikeRadialMask) > 0.5 ? pow(saturate(1.0 - dot(a, a)), 4.0) : 1.0;
    float bend = (side * 20.0) * mat(FerroFluidSpikeSideScale) + mat(FerroFluidSpikeTopBend);
    float top = mat(FerroFluidSpikeTopScale);

    float h0 = (s0 * radial) * top, h1 = (s1 * radial) * top, h2 = (s2 * radial) * top;
    float bx = at.x * bend, by = at.y * bend;
    float3 p = float3(bx * h0 + at.x, by * h0 + at.y, h0 + at.z);
    float dh1 = top * (radial * (s1 - s0)), dh2 = top * (radial * (s2 - s0));
    float t1y = second ? (0.1 - by * h0) + (y1 * bend) * h1 : ((y1 * bend) * h1 + y1) - p.y;
    float3 c = cross(float3((0.1 - bx * h0) + (x2 * bend) * h2, by * dh2, dh2), float3(bx * dh1, t1y, dh1));
    n = normalize(float(sign(c.z)) * c);
    float height = (s0 * top) * radial;
    last = float3(bx * height + at.x, by * height + at.y, height);
    return p;
}

/// `_fixed_Z`: the instance's offset along its z taken out of the vertex's z, Force Position Z put in.
[ForceInline]
float ferroUnlift(D4VertexIn v)
{
    float4 w0 = v.texcoord5(), w1 = v.texcoord6(), w2 = v.texcoord7();
    return (1.0 / sqrt(w0.z * w0.z + w1.z * w1.z + w2.z * w2.z)) * w2.w;
}

/// The spikes as the root's vertex animation; last frame's pose is this frame's height,
/// gathered in its own order.
public struct VfxFerroSpikes<let kFixedZ : int> : ID4VertexAnim
{
    public static bool lastPose() { return true; }
    public static void displace(D4VertexIn v, bool last, inout float3 p, inout float3 n)
    {
        float2 dist;
        float3 before;
        float3 moved = ferroSpikes(v, false, n, dist, before);
        if (last)
        {
            float z = v.position().z;
            p = float3(before.xy, kFixedZ != 0 ? ((z - ferroUnlift(v)) + before.z) + mat(ForcePositionZ) : before.z + z);
        }
        else
        {
            p = moved;
            if (kFixedZ != 0)
                p.z = (p.z - ferroUnlift(v)) + mat(ForcePositionZ);
        }
    }
};

/// `vfx_ferro_fluid_puddle*`: the instance's raw halves, kCount pairs from TEXCOORD8 (as
/// windNoisePair reads kUv1At and kUv1Of), then sample 0's distortion (xy), the glow, where
/// the spike's height (Emissive Height Min..Max, to Emissive Decay) leaves the fresnel (z),
/// and that height (w).
public struct VfxFerroUvs<let kFixedZ : int, let kCount : int, let kUv1At : int, let kUv1Of : int> : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        vfxSetColor(v, o);
        VfxActorInstance.raw(v, o);
        windNoisePairs(v, o, 8, kCount, kUv1At, kUv1Of);
        float3 n, last;
        float2 dist;
        float3 q = ferroSpikes(v, true, n, dist, last);
        float3 at = q;
        if (kFixedZ != 0)
            at.z = (q.z - ferroUnlift(v)) + mat(ForcePositionZ);
        float facing = vfxVertexFacing(VfxActorInstance.world(v), at, n);
        float rise = pow(saturate((q.z - mat(FerroFluidEmissiveHeightMax)) /
                                  (mat(FerroFluidEmissiveHeightMin) - mat(FerroFluidEmissiveHeightMax))),
                         mat(FerroFluidEmissiveDecay));
        vfxSetTexcoord(o, 8 + (kCount + 1) / 2,
                       float4(dist, saturate(1.0 - rise) * saturate(pow(facing, mat(FerroFluidEmissiveFresnelPower))), rise));
    }
};
