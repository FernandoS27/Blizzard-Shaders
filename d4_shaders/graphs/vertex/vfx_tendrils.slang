// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The hollow's tendrils (`vfx_actor_hollow_tendrils_multiRibbons`, P31 fork F):
// each ribbon a coil built from scratch in object space, its seeds read from
// texture 240 at the actor's seed, turned to face the eye (or up, by Camera Vs
// Up Facing). Unskinned: object_pose_vs_main places it.

implementing d4_shaders;
using namespace diablo4;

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
VfxTendril vfxTendril(VertexIn v)
{
    float2 uv0 = v.texcoord0().xy;
    float2 uv1 = v.texcoord1().xy;
    float seed = gActor[58].w;
    float4 seeds = tex240.SampleLevel(d4Sampler0, float2(frac(seed * 21.2000008) + uv1.x, frac(seed * 13.1999998) + uv1.y), 0.0);

    // The life cycle: a ping-pong at the seed's own pace, or always grown.
    float phase = frac((seeds.x + seeds.w) * 3.75999999);
    float shift = (seeds.z + seeds.w) * 10.0;
    float life = (mat(TendrilLifeTimeMax) - mat(TendrilLifeTimeMin)) * phase + mat(TendrilLifeTimeMin);
    float cycle = (shift + scene::time()) / life;
    float wave = abs(frac(cycle) * 2.0 + -1.0);
    float grow = life / (life * (1.0 - mat(TendrilFullLenghtTime)));
    float alive = ceil(frac((cycle + 0.5) * 0.5) * 2.0 + -1.0);
    float reveal = saturate((wave * grow) * alive);
    float shown = mat(InfiniteLifetime) > 0.5 ? 1.0 : reveal;

    float speed = (mat(TendrilDeformSpeedMax) - mat(TendrilDeformSpeedMin)) * seeds.w + mat(TendrilDeformSpeedMin);
    float len = (mat(TendrilLengthMax) - mat(TendrilLengthMin)) * seeds.x + mat(TendrilLengthMin);
    float amp = seeds.z * 0.0500000007 + 0.0500000007;
    float reach = shown * gActor[0].x;
    float waves = seeds.x * 6.0 + 6.0;
    float aim = mat(CameraVsUpFacing) > 0.5 ? 0.0 : 1.0;
    float sway = len * amp;
    float radius = (mat(RadiusPosMin) - mat(RadiusPosMax)) * seeds.x + mat(RadiusPosMax);
    float width = (mat(TendrilWidthMax) - mat(TendrilWidthMin)) * seeds.y + mat(TendrilWidthMin);
    float freq = reach * waves;
    float phase0 = seeds.w * 10.0;
    float pick = frac(seeds.w * 3000.0);
    float turn = frac(seeds.w * 1278.90002) * kTwoPi;
    float spin = (speed * kPi) * scene::time();
    float vNext = uv0.y + 0.0625;

    float3 eye = float3(vertex::applyRow(gCommon[52], vfxEyePosition()), vertex::applyRow(gCommon[53], vfxEyePosition()),
                        vertex::applyRow(gCommon[54], vfxEyePosition()));

    // The coil: its sense and lean from the seed, its turns along v.
    float side = pick * 2.0 + -1.0;
    float sense = float(sign(side));
    float lean = abs(side);
    float bend = (mat(TendrilMaxAngle) * -1.27323949) * lean + 1.5915494;
    float coil = (len * sense) * bend;
    float step = len / (coil * kTwoPi);
    float angle0 = ((uv0.y * kTwoPi) * reach) * step;
    float angle1 = ((vNext * kTwoPi) * reach) * step;

    // Where the tendril roots: out from the axis, towards a seeded heading.
    float rawHeadX = -(sense * cos(abs(lean * kHalfPi)));
    float rawHeadY = sin(pick * 12.566371 + -kTwoPi);
    float invLenHead = rsqrt(dot(float3(rawHeadX, rawHeadY, 0.0), float3(rawHeadX, rawHeadY, 0.0)));
    float headX = invLenHead * rawHeadX, headY = invLenHead * rawHeadY;
    float turnZ = pick * 0.100000001;
    float turnX = cos(turn), turnY = sin(turn);
    float invLenTurn = rsqrt(dot(float3(turnX, turnY, turnZ), float3(turnX, turnY, turnZ)));
    float3 base = float3(tendrilMix(headX, invLenTurn * turnX, aim) * radius, tendrilMix(headY, invLenTurn * turnY, aim) * radius,
                         ((turnZ * radius) * aim) * invLenTurn);

    float wavePhase = spin + phase0;
    float cosPhase = cos(wavePhase);
    float coilRadius0 = (cos(wavePhase + freq * uv0.y) - cosPhase) * sway + coil;
    float coilRadius1 = (cos(wavePhase + freq * vNext) - cosPhase) * sway + coil;
    float cosAngle0 = cos(angle0), sinAngle0 = sin(angle0), cosAngle1 = cos(angle1), sinAngle1 = sin(angle1);

    // The coil's frame: its axis between the root's heading and the eye.
    float eyeInv = rsqrt(dot(eye, eye));
    float3 eyeDir = float3(eyeInv * eye.x, eyeInv * eye.y, eyeInv * eye.z);
    float baseInv = rsqrt(dot(base, base));
    float3 coilAxis = float3(tendrilMix(eyeDir.x, baseInv * base.x, aim), tendrilMix(eyeDir.y, baseInv * base.y, aim),
                             tendrilMix(eyeDir.z, baseInv * base.z, aim));
    float invLenSide = rsqrt(dot(float3(-coilAxis.y, coilAxis.x, 0.0), float3(-coilAxis.y, coilAxis.x, 0.0)));
    float sideX = invLenSide * -coilAxis.y, sideY = coilAxis.x * invLenSide;
    float3 upRaw = float3(-(coilAxis.z * sideY), sideX * coilAxis.z, sideY * coilAxis.x - sideX * coilAxis.y);
    float invLenUp = rsqrt(dot(upRaw, upRaw));
    float3 upUnit = float3(invLenUp * upRaw.x, upRaw.y * invLenUp, upRaw.z * invLenUp);
    float3 up = float3(tendrilMix(upUnit.x, coilAxis.x, aim), tendrilMix(upUnit.y, coilAxis.y, aim),
                       tendrilMix(upUnit.z, coilAxis.z, aim));

    // The eye's frame in the ground plane, for the root (Camera Vs Up Facing).
    float invLenEye = rsqrt(dot(float3(eye.x, eye.y, 0.0), float3(eye.x, eye.y, 0.0)));
    float eyeX = invLenEye * eye.x, eyeY = invLenEye * eye.y;
    float invLenGround = rsqrt(dot(float3(-eyeY, eyeX, 0.0), float3(-eyeY, eyeX, 0.0)));
    float groundX = invLenGround * -eyeY, groundY = invLenGround * eyeX;
    float groundZ = groundY * eyeX - groundX * eyeY;
    float groundZUnit = groundZ * rsqrt(dot(float3(0.0, 0.0, groundZ), float3(0.0, 0.0, groundZ)));

    float ringCos0 = coilRadius0 * cosAngle0 - coil, ringSin0 = coilRadius0 * sinAngle0;
    float3 point0 = float3(mad(ringSin0, up.x, sideX * ringCos0), mad(ringSin0, up.y, sideY * ringCos0),
                           mad(ringSin0, up.z, 0.0));
    float3 root = float3(mad(base.y, eyeX, groundX * base.x), mad(base.y, eyeY, groundY * base.x), mad(base.z, groundZUnit, 0.0));
    float3 curve = float3((root.x + point0.x) + (base.x - root.x) * aim, (root.y + point0.y) + (base.y - root.y) * aim,
                          (root.z + point0.z) + (base.z - root.z) * aim);
    float ringCos1 = coilRadius1 * cosAngle1 - coil, ringSin1 = sinAngle1 * coilRadius1;
    float3 point1 = float3(mad(ringSin1, up.x, sideX * ringCos1), mad(ringSin1, up.y, sideY * ringCos1),
                           mad(ringSin1, up.z, 0.0));
    float3 segment = point1 - point0;
    float invLenSeg = rsqrt(dot(segment, segment));
    float3 segmentDir = float3(invLenSeg * segment.x, invLenSeg * segment.y, invLenSeg * segment.z);

    // The ribbon faces the eye, or up.
    float3 toEye = eye - curve;
    float invLenToEye = rsqrt(dot(toEye, toEye));
    float3 toEyeDir = invLenToEye * toEye;
    float3 n = float3(toEyeDir.x - toEyeDir.x * aim, toEyeDir.y - toEyeDir.y * aim, (1.0 - toEyeDir.z) * aim + toEyeDir.z);

    VfxTendril t;
    t.curve = curve;
    t.across = cross(n, segmentDir);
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
public struct VfxTendrilPose : vertex::IObjectPose
{
    public static void pose(VertexIn v, out float3 position, out float3 normal)
    {
        VfxTendril t = vfxTendril(v);
        float3 unit = float3(t.across.x * t.acrossInv, t.across.y * t.acrossInv, t.across.z * t.acrossInv);
        position = unit * t.offset + t.curve;
        normal = t.normal;
    }

    public static float4 tangent(VertexIn v, float3x3 normalMatrix)
    {
        VfxTendril t = vfxTendril(v);
        float3 unit = float3(t.across.x * t.acrossInv, t.across.y * t.acrossInv, t.across.z * t.acrossInv);
        return vertex::tangentOut(mul(normalMatrix, -unit), v.tangent().w);
    }

    public override static float3 lastPosition(VertexIn v, float3 position)
    {
        VfxTendril t = vfxTendril(v);
        return t.position();
    }
};

/// The pixel half's inputs: the actor's fade, the linear colour, uv0, and how
/// grown the tendril is, its shift and its phase.
public struct VfxTendrilUvs : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        VfxTendril t = vfxTendril(v);
        float4 color = v.color0();
        o.setColor0(float4(gammaDecode(color.xyz), color.w));
        o.setTexcoord3(float4(gActor[0].x, 0.0, 0.0, 0.0));
        o.setTexcoord7(float4(v.texcoord0().xy, 0.0, 0.0));
        o.setTexcoord9(float4(t.grown, frac(t.shift), t.phase, 0.0));
    }
};
