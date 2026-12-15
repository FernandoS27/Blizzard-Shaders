// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The hollow's tendrils (`vfx_actor_hollow_tendrils_multiRibbons`, P31 fork F):
// each ribbon a coil built from scratch in object space, its seeds read from
// texture 240 at the actor's seed, turned to face the eye (or up, by Camera Vs
// Up Facing). Unskinned: object_pose_vs_main places it.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

// Texture 240, the tendrils' seeds [inferred: four random numbers per texel].
#ifndef D4_T_tex240
#define D4_T_tex240 t0
#endif
#ifdef D4_VK_BINDINGS
[[vk::binding(D4_VK_T_tex240, 1)]]
#endif
Texture2D<float4> tex240 : register(D4_T_tex240);

/// One ribbon vertex: the curve's point, the ribbon's sideways axis (not unit,
/// with its 1/length) and offset along it, its normal, and what the pixel half reads.
struct VfxTendril
{
    float3 curve;
    float3 across;
    float acrossInv;
    float offset;
    float3 normal;
    float grown;
    float shift;
    float phase;

    /// The point, scaled the way last frame's pose takes it.
    float3 position() { return across * (acrossInv * offset) + curve; }
};

/// The listing's lerp towards @p b by @p t, folded where a side is zero.
[ForceInline]
float tendrilMix(float a, float b, float t) { return (b - a) * t + a; }

[ForceInline]
VfxTendril vfxTendril(D4VertexIn v)
{
    float2 uv0 = v.texcoord0().xy;
    float2 uv1 = v.texcoord1().xy;
    float seed = gActor[58].w;
    float4 s = tex240.SampleLevel(d4Sampler0, float2(frac(seed * 21.2000008) + uv1.x, frac(seed * 13.1999998) + uv1.y), 0.0);

    // The life cycle: a ping-pong at the seed's own pace, or always grown.
    float phase = frac((s.x + s.w) * 3.75999999);
    float shift = (s.z + s.w) * 10.0;
    float life = (mat(TendrilLifeTimeMax) - mat(TendrilLifeTimeMin)) * phase + mat(TendrilLifeTimeMin);
    float cycle = (shift + d4Time()) / life;
    float wave = abs(frac(cycle) * 2.0 + -1.0);
    float grow = life / (life * (1.0 - mat(TendrilFullLenghtTime)));
    float alive = ceil(frac((cycle + 0.5) * 0.5) * 2.0 + -1.0);
    float reveal = saturate((wave * grow) * alive);
    float shown = mat(InfiniteLifetime) > 0.5 ? 1.0 : reveal;

    float speed = (mat(TendrilDeformSpeedMax) - mat(TendrilDeformSpeedMin)) * s.w + mat(TendrilDeformSpeedMin);
    float len = (mat(TendrilLengthMax) - mat(TendrilLengthMin)) * s.x + mat(TendrilLengthMin);
    float amp = s.z * 0.0500000007 + 0.0500000007;
    float reach = shown * gActor[0].x;
    float waves = s.x * 6.0 + 6.0;
    float aim = mat(CameraVsUpFacing) > 0.5 ? 0.0 : 1.0;
    float sway = len * amp;
    float radius = (mat(RadiusPosMin) - mat(RadiusPosMax)) * s.x + mat(RadiusPosMax);
    float width = (mat(TendrilWidthMax) - mat(TendrilWidthMin)) * s.y + mat(TendrilWidthMin);
    float freq = reach * waves;
    float phase0 = s.w * 10.0;
    float pick = frac(s.w * 3000.0);
    float turn = frac(s.w * 1278.90002) * 6.28318548;
    float spin = (speed * 3.14159274) * d4Time();
    float vNext = uv0.y + 0.0625;

    float3 eye = float3(d4ApplyRow(gCommon[52], vfxEyePosition()), d4ApplyRow(gCommon[53], vfxEyePosition()),
                        d4ApplyRow(gCommon[54], vfxEyePosition()));

    // The coil: its sense and lean from the seed, its turns along v.
    float side = pick * 2.0 + -1.0;
    float sense = float(sign(side));
    float lean = abs(side);
    float bend = (mat(TendrilMaxAngle) * -1.27323949) * lean + 1.5915494;
    float coil = (len * sense) * bend;
    float step = len / (coil * 6.28318548);
    float a0 = ((uv0.y * 6.28318548) * reach) * step;
    float a1 = ((vNext * 6.28318548) * reach) * step;

    // Where the tendril roots: out from the axis, towards a seeded heading.
    float ax = -(sense * cos(abs(lean * 1.57079637)));
    float ay = sin(pick * 12.566371 + -6.28318548);
    float inv0 = rsqrt(dot(float3(ax, ay, 0.0), float3(ax, ay, 0.0)));
    float hx = inv0 * ax, hy = inv0 * ay;
    float tz = pick * 0.100000001;
    float tx = cos(turn), ty = sin(turn);
    float inv1 = rsqrt(dot(float3(tx, ty, tz), float3(tx, ty, tz)));
    float3 base = float3(tendrilMix(hx, inv1 * tx, aim) * radius, tendrilMix(hy, inv1 * ty, aim) * radius,
                         ((tz * radius) * aim) * inv1);

    float ph = spin + phase0;
    float c0 = cos(ph);
    float r0 = (cos(ph + freq * uv0.y) - c0) * sway + coil;
    float r1 = (cos(ph + freq * vNext) - c0) * sway + coil;
    float ca0 = cos(a0), sa0 = sin(a0), ca1 = cos(a1), sa1 = sin(a1);

    // The coil's frame: its axis between the root's heading and the eye.
    float eyeInv = rsqrt(dot(eye, eye));
    float3 eyeDir = float3(eyeInv * eye.x, eyeInv * eye.y, eyeInv * eye.z);
    float baseInv = rsqrt(dot(base, base));
    float3 f = float3(tendrilMix(eyeDir.x, baseInv * base.x, aim), tendrilMix(eyeDir.y, baseInv * base.y, aim),
                      tendrilMix(eyeDir.z, baseInv * base.z, aim));
    float sInv = rsqrt(dot(float3(-f.y, f.x, 0.0), float3(-f.y, f.x, 0.0)));
    float sx = sInv * -f.y, sy = f.x * sInv;
    float3 u = float3(-(f.z * sy), sx * f.z, sy * f.x - sx * f.y);
    float uInv = rsqrt(dot(u, u));
    float3 un = float3(uInv * u.x, u.y * uInv, u.z * uInv);
    float3 up = float3(tendrilMix(un.x, f.x, aim), tendrilMix(un.y, f.y, aim), tendrilMix(un.z, f.z, aim));

    // The eye's frame in the ground plane, for the root (Camera Vs Up Facing).
    float eInv = rsqrt(dot(float3(eye.x, eye.y, 0.0), float3(eye.x, eye.y, 0.0)));
    float ex = eInv * eye.x, ey = eInv * eye.y;
    float tInv = rsqrt(dot(float3(-ey, ex, 0.0), float3(-ey, ex, 0.0)));
    float qx = tInv * -ey, qy = tInv * ex;
    float qz = qy * ex - qx * ey;
    float qzn = qz * rsqrt(dot(float3(0.0, 0.0, qz), float3(0.0, 0.0, qz)));

    float rc0 = r0 * ca0 - coil, rs0 = r0 * sa0;
    float3 p0 = float3(mad(rs0, up.x, sx * rc0), mad(rs0, up.y, sy * rc0), mad(rs0, up.z, 0.0));
    float3 root = float3(mad(base.y, ex, qx * base.x), mad(base.y, ey, qy * base.x), mad(base.z, qzn, 0.0));
    float3 curve = float3((root.x + p0.x) + (base.x - root.x) * aim, (root.y + p0.y) + (base.y - root.y) * aim,
                          (root.z + p0.z) + (base.z - root.z) * aim);
    float rc1 = r1 * ca1 - coil, rs1 = sa1 * r1;
    float3 p1 = float3(mad(rs1, up.x, sx * rc1), mad(rs1, up.y, sy * rc1), mad(rs1, up.z, 0.0));
    float3 d = p1 - p0;
    float dInv = rsqrt(dot(d, d));
    float3 dn = float3(dInv * d.x, dInv * d.y, dInv * d.z);

    // The ribbon faces the eye, or up.
    float3 te = eye - curve;
    float teInv = rsqrt(dot(te, te));
    float3 ten = float3(teInv * te.x, teInv * te.y, teInv * te.z);
    float3 n = float3(ten.x - ten.x * aim, ten.y - ten.y * aim, (1.0 - ten.z) * aim + ten.z);

    VfxTendril t;
    t.curve = curve;
    t.across = float3(n.y * dn.z - n.z * dn.y, n.z * dn.x - n.x * dn.z, n.x * dn.y - n.y * dn.x);
    t.acrossInv = rsqrt(dot(t.across, t.across));
    t.offset = -((uv0.x + -0.25) * width);
    t.normal = n;
    t.grown = ((len * gActor[0].x) * shown) / width;
    t.shift = shift;
    t.phase = phase;
    return t;
}

/// The tendril's place and its facing; last frame's is this frame's, worked
/// out again in the listing's other order.
public struct VfxTendrilPose : ID4ObjectPose
{
    public static void pose(D4VertexIn v, out float3 p, out float3 n)
    {
        VfxTendril t = vfxTendril(v);
        float3 unit = float3(t.across.x * t.acrossInv, t.across.y * t.acrossInv, t.across.z * t.acrossInv);
        p = unit * t.offset + t.curve;
        n = t.normal;
    }

    public static float4 tangent(D4VertexIn v, float3x3 normalMatrix)
    {
        VfxTendril t = vfxTendril(v);
        float3 unit = float3(t.across.x * t.acrossInv, t.across.y * t.acrossInv, t.across.z * t.acrossInv);
        return d4TangentOut(mul(normalMatrix, -unit), v.tangent().w);
    }

    public static float3 lastPosition(D4VertexIn v, float3 p)
    {
        VfxTendril t = vfxTendril(v);
        return t.position();
    }
};

/// The pixel half's inputs: the actor's fade, the linear colour, uv0, and how
/// grown the tendril is, its shift and its phase.
public struct VfxTendrilUvs : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        VfxTendril t = vfxTendril(v);
        float4 c = v.color0();
        o.setColor0(float4(pow(c.xyz, 2.2), c.w));
        o.setTexcoord3(float4(gActor[0].x, 0.0, 0.0, 0.0));
        o.setTexcoord7(float4(v.texcoord0().xy, 0.0, 0.0));
        o.setTexcoord9(float4(t.grown, frac(t.shift), t.phase, 0.0));
    }
};
