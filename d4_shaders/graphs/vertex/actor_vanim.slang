// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The actors' vertex animations (ID4VertexAnim), each a graph's node over the
// skinned position and normal, its parameters by name.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

// The vertex rig's textures [inferred from their reads]: 149 holds a pivot a
// level (xyz) and its phase (w), one row a level read across by uv1.x; 45's
// height sizes those rows; 98 is the erratic rig's second noise. 100 is the
// pivot movement's noise, and with 99 the directional noise's.
#ifdef D4_VK_BINDINGS
#define D4_VANIM_ROLE(id) \
    [[vk::binding(D4_VK_T_tex##id, 1)]] Texture2D<float4> tex##id : register(D4_T_tex##id);
#else
#define D4_VANIM_ROLE(id) \
    Texture2D<float4> tex##id : register(D4_T_tex##id);
#endif
#ifndef D4_T_tex45
#define D4_T_tex45 t0
#endif
#ifndef D4_T_tex149
#define D4_T_tex149 t0
#endif
#ifndef D4_T_tex98
#define D4_T_tex98 t0
#endif
#ifndef D4_T_tex100
#define D4_T_tex100 t0
#endif
#ifndef D4_T_tex99
#define D4_T_tex99 t0
#endif
D4_VANIM_ROLE(45)
D4_VANIM_ROLE(149)
D4_VANIM_ROLE(98)
D4_VANIM_ROLE(100)
D4_VANIM_ROLE(99)

/// CBActor 58.w, the row the frost scrolls by (d4FrostScroll): the actor's own
/// time offset, added to the rig's phases and noise [inferred].
float d4VertexAnimSeed() { return gActor[58].w; }

/// Last frame's time: CBStatic 1.y [inferred: the frame's time step] back from
/// d4Time(), not before 0.
float d4LastFrameTime() { return max(d4Time() - gStatic[1].y, 0.0); }

/// `item_opaque_vertanim_pulse`: a wave runs out from a point local to the
/// item and pushes the surface along its normal. The vertex colour offsets the
/// wave's time (red), scales its amplitude (green) and its rate (blue), and
/// masks it (alpha); the distance mask fades it in over three units.
public struct VertexPulse : ID4VertexAnim
{
    public static void displace(D4VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float4 color = v.color0();
        float3 toCentre = float3(mat(LocalOffsetX), mat(LocalOffsetY), mat(LocalOffsetZ)) - position;
        float dist = sqrt((toCentre.y * toCentre.y + toCentre.z * toCentre.z) + toCentre.x * toCentre.x);
        float rate = mat(UseVertexColorB) > 0.5 ? min(max(color.z, 0.0), 1.0) * 1.5 + 0.5 : 1.0;
        float t = d4Time() + mat(EnvVertexOffsetMultiplier) * color.x;
        float phase = (mat(VertexAnimationPulseRate) * t) * rate - mat(VertexAnimationPulseDistanceOffsetMultiplier) * dist;
        float amplitude = (mat(UseVertexColorG) > 0.5 ? min(max(color.y, 0.0), 1.0) * 1.75 + 0.25 : 1.0) *
                          mat(VertexAnimationPulseAmplitude);
        float mask = (mat(VertAnimDistanceMask) > 0.5 ? saturate(dist * 0.333333343) : 0.140000001) * color.w;
        float wave = cos(phase) * 0.25 + 0.245000005;
        position = float3(((wave * normal.x) * amplitude) * mask, ((wave * normal.y) * amplitude) * mask,
                   ((wave * normal.z) * amplitude) * mask) + position;
    }
};

/// A turn by @p angle about @p axis through @p pivot (a level of the vertex rig).
struct D4AxisTurn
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
D4AxisTurn d4AxisTurn(float3 pivot, float3 axis, float angle)
{
    D4AxisTurn o;
    o.pivot = pivot;
    o.axis = axis;
    o.c = cos(angle);
    o.s = sin(angle);
    return o;
}

/// The pivot of the level @p row rows from the top (2.5, 1.5, 0.5), and its phase in w.
[ForceInline]
float4 d4VrigPivot(float u, float row, float rows)
{
    return tex149.SampleLevel(d4Sampler1, float2(u, row / rows), 1.0);
}

/// The rig's noise (texture 97) at a level's @p phase, scaled by @p scale: it scrolls
/// with time and the actor's own offset.
[ForceInline]
float d4VrigNoise(float phase, float scale)
{
    float t = d4Time();
    float speed = mat(VertAnimVRIGNoiseSpeed);
    float scroll = (t * 0.00999999978) * speed + d4VertexAnimSeed();
    return tex97.SampleLevel(d4Sampler0, float2(mad(sin(t * 0.100000001) * speed, phase * scale, scroll),
                                                mad(cos(t * 0.100000001) * speed, phase * scale, scroll)), 0.0).x;
}

/// The three levels moving the bind-pose position about their pivots, each
/// where uv1.y reaches it; the skinning's offset rides on top. Last frame's
/// position is this frame's.
[ForceInline]
void d4VrigMove(D4VertexIn v, D4AxisTurn level3, D4AxisTurn level2, D4AxisTurn level1, inout float3 position, inout float3 normal)
{
    float uv1y = v.texcoord1().y;
    float3 bind = v.position().xyz;
    float mask3 = min(max(uv1y - 2.0, 0.0), 1.0);
    float mask2 = min(max(uv1y - 1.0, 0.0), 1.0);
    float mask1 = min(max(uv1y, 0.0), 1.0);
    float3 moved = level2.move(level3.move(bind, mask3), mask2);
    position = (moved + (position - bind)) + mask1 * level1.delta(moved);
    normal = level1.turn(level2.turn(level3.turn(normal, mask3), mask2), mask1);
}

/// The rig's rows: texture 45's height, less one.
[ForceInline]
float d4VrigRows()
{
    uint width, height;
    tex45.GetDimensions(width, height);
    return float(int(height)) - 1.0;
}

/// A directional level: it turns about the axis across the pivot's direction
/// and the force's, by the noise at its phase times a wave. The last level
/// reads the noise and scales its angle a quarter further (@p scale 1.25).
[ForceInline]
D4AxisTurn d4VrigDirectional(float u, float row, float rows, float strength, float scale)
{
    float4 pivot = d4VrigPivot(u, row, rows);
    float phase = pivot.w + d4VertexAnimSeed();
    float wave = (phase * asfloat(0x3ECCCCCCu) + asfloat(0x3ECCCCCEu)) + sin(d4Time() * 0.200000003) * 0.400000006;
    float3 force = float3(mat(ForcePositionX), mat(ForcePositionY), mat(ForcePositionZ));
    float3 axis = normalize(cross(normalize(force - pivot.xyz), normalize(pivot.xyz)));
    return d4AxisTurn(pivot.xyz, axis, (((wave * scale) * strength) * mat(VertAnimVRIGNoiseStrength)) *
                                           mad(d4VrigNoise(phase, scale), 2.0, -1.0));
}

/// The `_vertanim_vrig_directional` shaders: each level turns towards the force
/// position by its own strength.
public struct VertexRigDirectional : ID4VertexAnim
{
    public override static bool lastPose() { return false; }
    public static void displace(D4VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float rows = d4VrigRows();
        float u = v.texcoord1().x;
        d4VrigMove(v, d4VrigDirectional(u, 2.5, rows, mat(VertAnimVRIGLevel3RotationStrength), 1.0),
                   d4VrigDirectional(u, 1.5, rows, mat(VertAnimVRIGLevel2RotationStrength), 1.0),
                   d4VrigDirectional(u, 0.5, rows, mat(VertAnimVRIGLevel1RotationStrength), 1.25), position, normal);
    }
};

/// An erratic level: the noise at its phase both tips its axis off the pivot's
/// direction and turns it; @p gust (the second noise) scales every level.
[ForceInline]
D4AxisTurn d4VrigErratic(float u, float row, float rows, float gust, float scale)
{
    float4 pivot = d4VrigPivot(u, row, rows);
    float noise = d4VrigNoise(pivot.w + d4VertexAnimSeed(), scale);
    float3 dir = normalize(pivot.xyz);
    float push = noise * 5.0;
    float3 axis = normalize(normalize(float3(dir.x + (1.0 - push), dir.y - push, dir.z)));
    return d4AxisTurn(pivot.xyz, axis, ((gust * scale) * mat(VertAnimVRIGNoiseStrength)) * mad(noise, 2.0, -1.0));
}

/// The `_vertanim_vrig_erratic` shaders: the levels shake on their own noise,
/// all three swelling with a second noise (texture 98) read at the time alone.
public struct VertexRigErratic : ID4VertexAnim
{
    public override static bool lastPose() { return false; }
    public static void displace(D4VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float t = d4Time() * 0.300000012;
        float speed = mat(VertAnimVRIGNoiseSpeed);
        float gust = tex98.SampleLevel(d4Sampler0, float2(speed * sin(t) + d4VertexAnimSeed(),
                                                          speed * cos(t) + d4VertexAnimSeed()), 0.0).x *
                         mat(VertAnimVRIGNoise2Strength) + 1.0;
        float rows = d4VrigRows();
        float u = v.texcoord1().x;
        d4VrigMove(v, d4VrigErratic(u, 2.5, rows, gust, 1.0), d4VrigErratic(u, 1.5, rows, gust, 0.75),
                   d4VrigErratic(u, 0.5, rows, gust, 0.75), position, normal);
    }
};

/// The `_pivotmovement` shaders: the vertex colour (×2−1) is each vertex's
/// offset from its pivot, turned about the rotation axis, which the noise
/// (texture 100) tips about z. The swing method picks the angle: 0 (and any
/// other) a sine swing plus the noise, 1 the amount curve's half-turns plus the
/// noise, 2 the swing's running phase. uv1.x, or the sign of the colour's
/// alpha, weighs the turn; the alpha also staggers each vertex's time. The
/// normal stays.
public struct VertexPivotMovement : ID4VertexAnim
{
    public static void displace(D4VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float t = last ? d4LastFrameTime() : d4Time();
        float4 color = v.color0();
        float3 axis = float3(mat(VertAnimPivotMoveRotationAxisX), mat(VertAnimPivotMoveRotationAxisY),
                             mat(VertAnimPivotMoveRotationAxisZ));
        float size = sqrt((axis.y * axis.y + axis.z * axis.z) + axis.x * axis.x);
        float sizeSq = size * size;
        float stagger = mat(VertAnimPivotSwingRandomScale) * color.w + d4VertexAnimSeed();
        float spin = mat(VertAnimNoiseSpeed) * t;
        float noise = tex100.SampleLevel(d4Sampler0, float2(mad(sin(spin) * sizeSq, mat(VertAnimNoiseSize), stagger),
                                                            mad(cos(spin) * sizeSq, mat(VertAnimNoiseSize), stagger)), 0.0).x *
                      mat(VertAnimNoiseStrength);
        float phase = mad(t, mat(VertAnimPivotSwingSpeed) * (stagger * 0.25 + 1.0), stagger);
        float swing = mad(sin(phase), mad(stagger, mat(VertAnimPivotSwingAmount) * sizeSq, mat(VertAnimPivotSwingMin)),
                          mat(VertAnimPivotSwingPushMax) * sizeSq) + noise;
        float method = mat(PivotSwingMethod);
        float angle = method == 0.0 ? swing
                    : method == 1.0 ? mat(PivotMovementAmountCurve) * asfloat(0x40490FDCu) + noise
                    : method == 2.0 ? phase : swing;
        float3 unitAxis = normalize(axis);
        float tilt = noise * mat(VertAnimPivotSwingAxisVariation);
        float cosTilt = cos(tilt), sinTilt = sin(tilt);
        D4AxisTurn turn = d4AxisTurn(float3(0.0, 0.0, 0.0),
                                     normalize(float3(cosTilt * unitAxis.x - sinTilt * unitAxis.y,
                                                      cosTilt * unitAxis.y + sinTilt * unitAxis.x, unitAxis.z)),
                                     angle);
        float weight = mat(UseWeightFromMesh) > 0.5 ? v.texcoord1().x : float(sign(color.w));
        position = weight * turn.spin(mad(color.xyz, 2.0, -1.0) * mat(VertAnimPivotEffectScale)) + position;
    }
};

/// The `_noise_directional` shaders: two noises (texture 100 through transform 6,
/// 99 through transform 4) multiplied, with contrast, pick an amount between the
/// min and the max that pushes the vertex along a direction: (0) its position,
/// (2) the vertex colour, (3) the material's, (1 and any other) its normal. The
/// noise reads the angle and height in the bounds (source 0), uv0 (1) or uv1
/// (2); the colour's alpha masks it.
public struct VertexNoiseDirectional : ID4VertexAnim
{
    public static void displace(D4VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float4 obj = v.position();
        float4 color = v.color0();
        float source = mat(VertAnimNoiseSource);
        float2 uv = mad(v.texcoord1().xy, float(source == 2.0),
                        mad(float2(d4BoundsAngle(obj), 1.0 - d4BoundsAt(obj, 2)), float(source == 0.0),
                            v.texcoord0().xy * float(source == 1.0)));
        float noise = saturate((tex100.SampleLevel(d4Sampler0, d4UvTransform(6, uv), 0.0).x *
                                mat(VertAnimNoiseContrastFactor)) *
                               tex99.SampleLevel(d4Sampler0, d4UvTransform(4, uv), 0.0).x);
        float amount = (mat(VertAnimNoiseMax) - mat(VertAnimNoiseMin)) * noise + mat(VertAnimNoiseMin);
        float mode = mat(VertAnimNoiseDirection);
        float3 dir = mode == 0.0   ? position
                     : mode == 1.0 ? normal
                     : mode == 2.0 ? mad(color.xyz, 2.0, -1.0)
                     : mode == 3.0 ? float3(mat(VertAnimNoiseDirectionX), mat(VertAnimNoiseDirectionY),
                                            mat(VertAnimNoiseDirectionZ))
                                   : normal;
        dir = dir + 9.99999975e-06;
        position = ((dir * color.w) * rsqrt(dot(dir, dir))) * amount + position;
    }
};
