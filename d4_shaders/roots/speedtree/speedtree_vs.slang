// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// SpeedTree's vertex root. A tree instance arrives in the instance stream:
// TEXCOORD9 its up axis, TEXCOORD10 its forward one, TEXCOORD11 its position
// and scale. A vertex packs its position at two LODs (POSITION, TEXCOORD0; the
// UV in their .w), its normal and tangent as points of a Fibonacci sphere
// (TEXCOORD1), its wind's weights and directions (TEXCOORD2, 3, 8), and a push
// (TEXCOORD12, this frame's in .xy and last frame's in .zw). The wind runs
// twice, on this frame's rows of its buffer and on last frame's, in a frame the
// tree's axes span about its up axis; SpeedTree 8 and 9 differ in the wind alone.

#include "prelude.slangh"

namespace diablo4::speedtree
{
/// A packed channel's byte, 0..255, and a nibble's step (1 / 15): the LOD blend and
/// the fades are nibbles.
static const float kByteMax = 255.0;
static const float kNibbleStep = 0.06666667;
/// The 256-point Fibonacci sphere: z from 1 - 1/256 down by 2/256, turned by the
/// golden angle.
static const float kFibonacciTopZ = 0.99609375;
static const float kFibonacciStepZ = 0.0078125;
static const float kGoldenAngle = 2.3999631;
/// The leaves' atlases, the cell a byte names: SpeedTree 8's 6x6 (a row 36 cells,
/// 255 / 36 rows a unit), a fifth of the run's span a cell; SpeedTree 9's 9x9 (255 / 81),
/// an eighth.
static const float kAtlas8Cells = 6.0;
static const float kAtlas8RowCells = 36.0;
static const float kAtlas8Rows = 7.0833335;
static const float kAtlas8InvCells = 0.16666667;
static const float kAtlas8Step = 0.2;
static const float kAtlas9Cells = 9.0;
static const float kAtlas9RowCells = 81.0;
static const float kAtlas9Rows = 3.148148;
static const float kAtlas9InvCells = 0.11111111;
static const float kAtlas9Step = 0.125;
/// SpeedTree 8's trunk: the hash its phase takes from the anchor, the oscillation's
/// rate, how far the bend lowers the point, and the leaves' ripple up the height
/// (about 2 pi); the flutter's second push, across the wind.
static const float kPhaseHash = 775.34;
static const float kOscillationRate = 7.0;
static const float kBendDrop = 0.25;
static const float kRippleRate = 6.28;
static const float kFlutterAcross = 0.57;
/// SpeedTree 9's noise: the centre its z lifts a branch or a gust about, and its x bends
/// the tree about.
static const float kLiftCentre = 1.5;
static const float kBendCentre = 0.25;

/// Point @p i of the 256-point Fibonacci sphere SpeedTree packs a direction as.
float3 fibonacciDirection(float i)
{
    float z = kFibonacciTopZ - i * kFibonacciStepZ;
    float r = sqrt(1.0 - z * z);
    float phi = i * kGoldenAngle;
    return float3(cos(phi) * r, sin(phi) * r, z);
}

/// The tree's frame: its axes, and the two directions of the plane across its
/// up axis the wind is worked out in.
public struct Frame
{
    public float3 up, forward, side;
    public float2 e1, e2;

    /// A direction's xy into the wind's plane, and back.
    public float2 into(float2 d) { return float2(mad(e2.x, d.y, e1.x * d.x), mad(e2.y, d.y, e1.y * d.x)); }
    public float2 outOf(float2 d) { return float2(mad(e1.y, d.y, e1.x * d.x), mad(e2.y, d.y, e2.x * d.x)); }

    /// A point of the wind's frame along the tree's axes.
    public float3 toTree(float3 position)
    {
        float2 a = outOf(position.xy);
        return mad(up, position.z, mad(side, a.y, forward * a.x));
    }
};

Frame frame(VertexIn v)
{
    Frame f;
    f.up = v.texcoord9().xyz;
    f.forward = v.texcoord10().xyz;
    f.side = normalize(cross(f.up, f.forward));
    if (abs(dot(f.side, float3(0.0, 0.0, 1.0))) > abs(dot(f.forward, float3(0.0, 0.0, 1.0))))
    {
        f.e2 = normalize(float3(-f.forward.y, f.forward.x, 0.0)).xy;
        f.e1 = normalize(float3(f.e2.y, -f.e2.x, 0.0)).xy;
    }
    else
    {
        f.e1 = normalize(float3(f.side.y, -f.side.x, 0.0)).xy;
        f.e2 = normalize(float3(-f.e1.y, f.e1.x, 0.0)).xy;
    }
    return f;
}

/// The vertex between its two LODs, by this frame's (low) or last frame's
/// (high) nibble of TEXCOORD8.x.
float3 lodPosition(VertexIn v, bool last)
{
    uint lods = uint(v.texcoord8().x * kByteMax);
    float lod = float(last ? lods >> 4 : lods & 15u) * kNibbleStep;
    float3 t0 = v.texcoord0().xyz;
    return (v.position().xyz - t0) * lod + t0;
}

/// One run of the wind: the point displaced in the wind's frame, the normal it
/// bends (this frame's run alone), and the height factor (TEXCOORD1.w).
public struct Wind
{
    public float3 position, normal;
    public float height;
};

public interface IWind
{
    /// @p last runs on last frame's rows.
    static Wind wind(VertexIn v, Frame frame, bool last);
}

/// The tree's point in world space.
float3 toWorld(VertexIn v, Frame frame, float3 position)
{
    float4 at = v.texcoord11();
    float3 t = frame.toTree(position);
    return float3(t.x * at.w + at.x, t.y * at.w + at.y, t.z * at.w + at.z);
}
} // namespace diablo4::speedtree

/// SpeedTree 8's wind, from CBWind8's 13 rows a run.
public struct Tree8Wind : speedtree::IWind
{
    public static speedtree::Wind wind(VertexIn v, speedtree::Frame frame, bool last)
    {
        int b = last ? 13 : 0;
        float4 w0 = gWind8[b], w1 = gWind8[b + 1], w2 = gWind8[b + 2], w3 = gWind8[b + 3], w4 = gWind8[b + 4],
               w5 = gWind8[b + 5], w6 = gWind8[b + 6], w7 = gWind8[b + 7], w8 = gWind8[b + 8], w9 = gWind8[b + 9],
               w10 = gWind8[b + 10], w11 = gWind8[b + 11];
        float4 t2 = v.texcoord2(), t8 = v.texcoord8(), t12 = v.texcoord12();
        float4 packed = v.texcoord1();
        float2 anchor = v.texcoord11().xy;
        float3 p = speedtree::lodPosition(v, last);
        float2 lp = frame.into(p.xy);
        float pz = p.z;
        float3 n1 = speedtree::fibonacciDirection(packed.x);
        float2 ln1 = frame.into(n1.xy);

        speedtree::Wind o;
        o.height = max(min(w1.x * pz, 2.0), -1.0);

        // The cell of the 6x6 atlas TEXCOORD2.z names.
        float q = t2.z * speedtree::kByteMax;
        float row = floor(t2.z * speedtree::kAtlas8Rows);
        float c = q - row * speedtree::kAtlas8RowCells;
        float col = floor(c * speedtree::kAtlas8InvCells);
        float2 cell = float2((c - col * speedtree::kAtlas8Cells) * speedtree::kAtlas8Step * (w3.x - w2.x),
                             col * speedtree::kAtlas8Step * (w3.y - w2.y));

        // The trunk's sway: a bend along the wind and a twist about the up axis.
        float4 gust = speedtree::windNoiseMap.SampleLevel(d4Sampler0, float2(w4.x + anchor.x, w4.y + anchor.y), 0.0);
        float gx = gust.x - 0.5, gw = gust.w - 0.5;
        float hh = w1.x * max(pz - w4.w * (1.0 / w1.x), 0.0);
        float twist = ((w5.z + w5.z) * gw - w5.z) * hh;
        float sn = sin(twist), cs = cos(twist);
        float halfInv = 0.5 / w1.x;
        float hh2 = hh * hh;
        float bend = hh2 * halfInv * (w5.y * gx + w5.x);
        float2 lp2 = float2(bend * w0.x + lp.x, bend * w0.y + lp.y);
        float phase = w5.w + frac(anchor.x * speedtree::kPhaseHash);
        float osc = hh2 * 0.5 * halfInv * sin(phase * speedtree::kOscillationRate) * w5.y;
        float2 lp3 = float2(lp2.x - osc * w0.y, lp2.y + osc * w0.x);
        float2 r = float2(mad(lp3.y, sn, lp3.x * cs), mad(lp3.y, cs, -(sn * lp3.x)));
        float z2 = pz - bend * speedtree::kBendDrop;
        float sz = sin(pz * speedtree::kRippleRate * w1.x);

        // The branches: along their direction bent by the wind.
        float3 bd = float3(w9.x * w0.x + ln1.x, w9.x * w0.y + ln1.y, w9.x * w0.z + n1.z);
        float2 uv2 = float2(w8.w * r.x + anchor.x + w8.x, w8.w * r.y + anchor.y + w8.y);
        float s2 = speedtree::windNoiseMap.SampleLevel(d4Sampler0, uv2, 0.0).y + 0.5;
        float bw = t2.y * (last ? t8.z : t8.y) * w1.z * s2 * w9.y;
        float3 p4 = float3(bw * bd.x + r.x, bw * bd.y + r.y, z2 + bw * bd.z);
        o.normal = normalize(float3(bw * w0.x * w11.w + ln1.x, bw * w0.y * w11.w + ln1.y, n1.z));

        // The leaves: a flutter along the wind turned off their own direction.
        float3 n3 = normalize(speedtree::fibonacciDirection(packed.w));
        float ad = abs(dot(n3, w0.xyz));
        float f1 = (w10.w * ad + -1.0) * (1.0 - w2.w) + 1.0;
        float2 uv3 = float2(cell.x * w6.w + anchor.x + w7.z * sz + w6.x, cell.y * w6.w + anchor.y + w6.y);
        float s3 = speedtree::windNoiseMap.SampleLevel(d4Sampler0, uv3, 0.0).y;
        float g = ad * w2.w;
        float3 dir = normalize(float3(w0.x - w0.x * g, w0.y - w0.y * g, (w3.w - w0.z) * g + w0.z));
        float lw = t2.x * w1.y * f1 * (w7.y * s3 + w7.x);
        float3 p5 = float3(p4.x + lw * dir.x, p4.y + lw * dir.y, p4.z + lw * dir.z);
        float3 cr2 = cross(cross(n3, dir), dir);
        float lw2 = lw * speedtree::kFlutterAcross;
        float3 p6 = float3(p5.x + lw2 * cr2.x, p5.y + lw2 * cr2.y, p5.z + lw2 * cr2.z);

        // The push, then back to the length the wind left it at.
        float len = sqrt(p6.x * p6.x + p6.y * p6.y + p6.z * p6.z);
        float hs = saturate(o.height);
        hs = hs * hs;
        float2 push = last ? t12.zw : t12.xy;
        float3 p7 = float3(p6.x + hs * push.x, p6.y + hs * push.y, p6.z);
        o.position = p7 * (rsqrt(dot(p7, p7)) * len);
        return o;
    }
};

/// SpeedTree 9's wind, from CBWind9's 12 rows a run.
public struct Tree9Wind : speedtree::IWind
{
    /// The cell of the 9x9 atlas @p packed names, scaled by the run's rows 2 - 1.
    static float2 cell(float packed, float4 w1, float4 w2)
    {
        float q = packed * speedtree::kByteMax;
        float row = floor(packed * speedtree::kAtlas9Rows);
        float c = q - row * speedtree::kAtlas9RowCells;
        float col = floor(c * speedtree::kAtlas9InvCells);
        return float2((c - col * speedtree::kAtlas9Cells) * speedtree::kAtlas9Step * (w2.x - w1.x),
                      col * speedtree::kAtlas9Step * (w2.y - w1.y));
    }

    /// One level of branches: weight @p k along their direction @p d, turned
    /// toward the wind by the noise at their cell. The second level rounds its
    /// lift in another order.
    static float3 branch(float3 position, float k, float weight, float3 d, float2 cellAt, float4 w0, float4 wa, float4 wb,
                         float2 anchor, bool second)
    {
        float3 o = float3(k * d.x, k * d.y, k * d.z);
        float t = dot(d, w0.xyz);
        float3 wd = normalize(float3(w0.x, w0.y, t * t + w0.z));
        float2 uv = float2(wa.x + anchor.x + cellAt.x * wa.w + wb.w * weight * wd.x,
                           wa.y + anchor.y + cellAt.y * wa.w + wb.w * weight * wd.y);
        float4 s = speedtree::windNoiseMap.SampleLevel(d4Sampler0, uv, 0.0);
        float sx = s.x - 0.5;
        float a = sx * wd.z + wb.z * s.y;
        float m = wb.x * (speedtree::kLiftCentre - s.z);
        float mz = second ? (speedtree::kLiftCentre - s.z) * wd.z * wb.x : m * wd.z;
        float u = m + wb.y * sx;
        float3 e = float3(weight * wd.x * u + o.x, weight * wd.y * u + o.y, (mz + a * wb.y) * weight + o.z);
        float scale = rsqrt(dot(e, e)) * k;
        return float3(position.x - o.x + scale * e.x, position.y - o.y + scale * e.y, position.z - o.z + scale * e.z);
    }

    public static speedtree::Wind wind(VertexIn v, speedtree::Frame frame, bool last)
    {
        int b = last ? 12 : 0;
        float4 w0 = gWind9[b], w1 = gWind9[b + 1], w2 = gWind9[b + 2], w3 = gWind9[b + 3], w4 = gWind9[b + 4],
               w5 = gWind9[b + 5], w6 = gWind9[b + 6], w7 = gWind9[b + 7], w8 = gWind9[b + 8], w9 = gWind9[b + 9],
               w10 = gWind9[b + 10], w11 = gWind9[b + 11];
        float4 t2 = v.texcoord2(), t3 = v.texcoord3(), t12 = v.texcoord12();
        float2 anchor = v.texcoord11().xy;
        float3 p = speedtree::lodPosition(v, last);
        float2 lp = frame.into(p.xy);
        float3 n1 = speedtree::fibonacciDirection(v.texcoord1().x);
        float2 ln1 = frame.into(n1.xy);

        speedtree::Wind o;
        o.height = max(min((1.0 / w2.z) * p.z, 2.0), -1.0);

        // The whole tree's bend.
        float2 uvB = float2(w9.x + anchor.x + w9.w * lp.x + w10.z * t2.w * w0.x,
                            w9.y + anchor.y + w9.w * lp.y + w10.z * t2.w * w0.y);
        float4 sb = speedtree::windNoiseMap.SampleLevel(d4Sampler0, uvB, 0.0);
        float gb = w10.y * (sb.x - speedtree::kBendCentre);
        float3 dd = float3(w0.x * t2.w * gb, w0.y * t2.w * gb, (gb * w0.z + w10.x * sb.y) * t2.w);
        float3 q = float3(dd.x + lp.x, dd.y + lp.y, dd.z + p.z);
        o.normal = normalize(float3(ln1.x - dd.x * w10.w, ln1.y - dd.y * w10.w, n1.z - dd.z * w10.w));

        // Two levels of branches, each where it has weight.
        float k1 = w11.x * t3.x;
        if (k1 > 0.0)
            q = branch(q, k1, t3.x, speedtree::fibonacciDirection(t3.y), cell(t3.z, w1, w2), w0, w7, w8, anchor, false);
        float k2 = w2.w * t2.x;
        if (k2 > 0.0)
            q = branch(q, k2, t2.x, speedtree::fibonacciDirection(t2.y), cell(t2.z, w1, w2), w0, w5, w6, anchor, true);

        // Gusts, growing with the height above the trunk's start, kept to the length they found.
        float len = sqrt(q.x * q.x + q.y * q.y + q.z * q.z);
        if (len > 0.0)
        {
            float hz = max(q.z - w1.w * w2.z, 0.0) / w2.z;
            hz = hz * hz;
            float2 uv = float2(w3.x + anchor.x + w4.w * hz * w0.x, w3.y + anchor.y + w4.w * hz * w0.y);
            float4 s = speedtree::windNoiseMap.SampleLevel(d4Sampler0, uv, 0.0);
            float sx = s.x - 0.5;
            float3 a = float3(w0.x * sx + w0.y * s.y * w4.z, w0.y * sx - w0.x * s.y * w4.z, w0.z * sx);
            float m = w4.x * (speedtree::kLiftCentre - s.z);
            float3 g = (m * w0.xyz + a * w4.y) * hz + q;
            q = g * (rsqrt(dot(g, g)) * len);
        }

        // The push, then back to the length the wind left it at.
        float len2 = sqrt(q.x * q.x + q.y * q.y + q.z * q.z);
        float hs = saturate(o.height);
        hs = hs * hs;
        float2 push = last ? t12.zw : t12.xy;
        float3 p7 = float3(q.x + hs * push.x, q.y + hs * push.y, q.z);
        float r = rsqrt(dot(p7, p7));
        o.position = float3(r * len2 * p7.x, r * len2 * p7.y, len2 * p7.z * r);
        return o;
    }
};

[shader("vertex")]
public Interpolants speedtree_vs_main<G : speedtree::IUvs, W : speedtree::IWind>(VertexIn v)
{
    speedtree::Frame f = speedtree::frame(v);
    speedtree::Wind now = W.wind(v, f, false);
    float3 wp = speedtree::toWorld(v, f, now.position);
    float4x4 view = scene::view();
    float4 viewPos = float4(vertex::applyRow(view[0], wp), vertex::applyRow(view[1], wp), vertex::applyRow(view[2], wp),
                            vertex::applyRow(view[3], wp));

    Interpolants o;
    o.setPosition(mul(scene::projection(), viewPos));
    o.setTexcoord0(float4(viewPos.xyz, 0.0));
    o.setTexcoord1(float4(normalize(mul((float3x3)view, f.toTree(now.normal))), now.height));
    float3 tangent = speedtree::fibonacciDirection(v.texcoord1().z);
    float3 t = f.toTree(float3(f.into(tangent.xy), tangent.z));
    o.setTexcoord2(float4(vertex::unitOrZero(mul((float3x3)view, t)), 1.0));

    float3 pwp = speedtree::toWorld(v, f, W.wind(v, f, true).position);
    float4x4 prevView = scene::prevView();
    o.setTexcoord4(vertex::prevClip(float3(vertex::applyRow(prevView[0], pwp), vertex::applyRow(prevView[1], pwp),
                                     vertex::applyRow(prevView[2], pwp))));

    float4x4 pigment = scene::pigmentProjection();
    uint fades = uint(v.texcoord8().w * speedtree::kByteMax);
    G.vertex(v, float3(vertex::applyRow(pigment[0], wp), vertex::applyRow(pigment[1], wp), vertex::applyRow(pigment[3], wp)),
             float(fades >> 4) * speedtree::kNibbleStep * max(appearance::fadeFloor(), float(fades & 15u) * speedtree::kNibbleStep), o);
    return o;
}
