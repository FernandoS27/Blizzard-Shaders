// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The vertex halves of P32's last effects (fork D) that graphs/vertex/vfx/uvs.slang cannot route:
// uv0 raw at TEXCOORD7 and the pairs from TEXCOORD9.

#include "prelude.slangh"
__include "graphs/vertex/vfx/ferro";
__include "graphs/vertex/vfx/uvs";

namespace diablo4::vertex
{
/// The bat plume's pulse phase per unit of the colour's green.
static const float kPlumePhaseScale = asfloat(0x418F4CF3u); // 17.9126
/// The tick's walk: the gait's phase per unit of the blue, a leg's swing about z
/// and x (pi/10 and pi/5) and the body's sway (pi/25), the splay per unit of
/// Vertex Offset Strength, the body's pivot depth, and the whole's scale.
static const float kTickGaitPhase = 20.0;
static const float kTickSwingZ = asfloat(0x3EA0D97Cu);
static const float kTickSwingX = asfloat(0x3F20D97Cu);
static const float kTickSway = asfloat(0x3E00ADFDu);
static const float kTickSplay = 0.05;
static const float kTickPivotDepth = 6.5;
static const float kTickScale = 0.1;
} // namespace diablo4::vertex

/// An actor form with uv0 raw at TEXCOORD7, kCount pairs from TEXCOORD9 as windNoisePair
/// reads kUv1At and kUv1Of, then F's fresnel in the interpolant after them.
public struct VfxActorUv0ListUvs<S : IVfxActorSpace, F : IVfxVertexFresnel, let kCount : int, let kUv1At : int,
                                 let kUv1Of : int> : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        vfxSetColor(v, o);
        S.raw(v, o);
        o.setTexcoord7(float4(v.texcoord0().xy, 0.0, 0.0));
        windNoisePairs(v, o, 9, kCount, kUv1At, kUv1Of);
        o.setTexcoord(9 + (kCount + 1) / 2, F.value(vfxVertexFacing(S.world(v), S.position(v), S.normal(v))));
    }
};

/// `vfx_hatred_trail`: VfxRopeUvs with uv0 raw at TEXCOORD7, TEXCOORD1 at TEXCOORD8 and the
/// pairs (codes as VfxRopeUvs's) from TEXCOORD9.
public struct VfxTrailUvs<let kCount : int, let kPairs0 : int, let kPairs7 : int> : vertex::IGraph
{
    static int code(int j) { return ((j < 7 ? kPairs0 : kPairs7) >> (4 * (j % 7))) & 15; }

    public static void vertex(VertexIn v, inout Interpolants o)
    {
        vfxSetColor(v, o);
        o.setTexcoord3(float4(v.color1().w, 0.0, 0.0, 0.0));
        o.setTexcoord7(float4(v.texcoord0().xy, 0.0, 0.0));
        o.setTexcoord8(v.texcoord1());
        for (int j = 0; j < kCount; j += 2)
        {
            float2 second = j + 1 < kCount ? vfxRopePair(v, code(j + 1)) : float2(0.0, 0.0);
            vfxSetTexcoord(o, 9 + j / 2, float4(vfxRopePair(v, code(j)), second));
        }
    }
};

/// `vfx_actor_unique_batPlume`: the surface pushed along its normal by a sine of the time
/// (offset by the vertex's red, scaled by Red Channel Time Offset) at the pulse's rate, its
/// phase spread by the vertex's green, its amplitude by the red. Last frame's pose takes this
/// frame's time.
public struct VfxBatPlumePulse : vertex::IAnim
{
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float4 color = v.color0();
        float phase = (scene::time() + mat(RedChannelTimeOffset) * color.x) * mat(VertexAnimationPulseRate) +
                      color.y * vertex::kPlumePhaseScale;
        float amount = (sin(phase) * color.x) * mat(VertexAnimationPulseAmplitude);
        position = amount * normal + position;
    }
};

/// VfxActorUv0ListUvs with uv1 raw at TEXCOORD8.
public struct VfxActorUv01ListUvs<S : IVfxActorSpace, F : IVfxVertexFresnel, let kCount : int, let kUv1At : int,
                                  let kUv1Of : int> : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        VfxActorUv0ListUvs<S, F, kCount, kUv1At, kUv1Of>.vertex(v, o);
        o.setTexcoord8(float4(v.texcoord1().xy, 0.0, 0.0));
    }
};

/// `vfx_actor_unique_dreg_caster_tick_vertexAnimated`: a tick's legs walk. The vertex's red
/// marks a leg (its fraction picks the side), its blue the gait's phase. A leg swings about x
/// and z by the gait (pi/5 and pi/10); the body sways (pi/25) and, below its pivot (6.5 down),
/// splays out by Vertex Offset Strength. All is scaled by 0.1 and pushed by the pulse maps
/// (108 by 97, transforms 5 and 2). Last frame's pose takes this frame's time.
public struct VfxDregTickWalk : vertex::IAnim
{
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float4 color = v.color0();
        float gait = scene::time() * mat(VertAnimSpeed) + color.z * vertex::kTickGaitPhase;
        float leg = asSwitch(color.x);
        float body = 1.0 - leg;
        float side = toSigned(frac(color.x * 2.0));
        float swingZ = ((leg * vertex::kTickSwingZ) * cos(gait)) * side;
        float swingX = ((leg * vertex::kTickSwingX) * sin(gait)) * side;
        float sway = (body * vertex::kTickSway) * sin(gait);

        float cosX = cos(swingX), sinX = sin(swingX);
        float rolledY = mad(position.z, sinX, mad(position.y, cosX, 0.0));
        float rolledZ = mad(position.z, cosX, mad(position.y, -sinX, 0.0));
        float cosSway = cos(sway), sinSway = sin(sway);
        float swayedX = mad(rolledY, sinSway, cosSway * position.x);
        float swayedY = mad(rolledY, cosSway, -(position.x * sinSway));
        float cosZ = cos(swingZ), sinZ = sin(swingZ);
        float turnedX = mad(swayedY, sinZ, swayedX * cosZ);
        float turnedY = mad(swayedY, cosZ, -(sinZ * swayedX));

        float splay = (body * (mat(VertexOffsetStrength) * vertex::kTickSplay)) * saturate(float(-sign(turnedX)));
        float widen = splay * abs(turnedX) + 1.0;
        float splayedX = widen * turnedX;
        float splayedZ = (splay * abs(splayedX * 0.5) + 1.0) * ((leg * 0.5 - vertex::kTickPivotDepth) + rolledZ) + vertex::kTickPivotDepth;
        float3 pulse = (vertex::maskMap.SampleLevel(d4Sampler0, uvTransform(5, v.texcoord0().xy), 0.0).xyz *
                        vertex::noiseMap.SampleLevel(d4Sampler0, uvTransform(2, v.texcoord0().xy), 0.0).xyz) *
                       mat(VertexAnimationPulseAmplitude);
        position = pulse + float3(splayedX * vertex::kTickScale, (turnedY * vertex::kTickScale) * widen, splayedZ * vertex::kTickScale);
    }
};

/// `vfx_ferro_fluid_puddle` (the flat one): one spike sample, its tip 1 - |cell| and no Spike
/// Strength; noise map 97 (Noise Map 1 Influence) and the unclamped radial falloff, returned in
/// @p falloff, scale it. Returns the height before Top Scale; @p dist is sample 0's distortion.
[ForceInline]
float ferroFlatSpike(VertexIn v, out float2 dist, out float falloff)
{
    float3 at = v.position().xyz;
    float2 uv0 = v.texcoord0().xy;
    float2 scroll = float2(scene::time() * mat(FerroFluidSpikeSpeedX), scene::time() * mat(FerroFluidSpikeSpeedY));
    float2 uv = ferroUv(at.xy, ferroPolar(at.x + 0.5, at.y + 0.5), scroll);
    float2 distort = toSigned(vertex::distortionMap.SampleLevel(d4Sampler1, uvTransform(0, uv), 0.0).xy);
    dist = float2(mat(UVDistortion1UStrength) * distort.x, mat(UVDistortion1VStrength) * distort.y) *
           mat(UVDistortionGlobalStrength);
    float2 cell = toSigned(frac(float2(mat(FerroFluidSpikeDensityU) * uv.x, mat(FerroFluidSpikeDensityV) * uv.y) + dist));
    float2 inArea = (1.0 / mat(FerroFluidVertexAnimArea)) * (uv0 - 0.5);
    float mask = vertex::maskMap.SampleLevel(d4Sampler0, mat(UVDistortionSpikeMaskStrength) * dist + uvTransform(3, uv0), 0.0).x;
    float noise = (vertex::noiseMap.SampleLevel(d4Sampler0, uvTransform(1, uv), 0.0).x - 1.0) *
                  mat(FerroFluidNoiseMap1Influence) + 1.0;
    float2 tip = pow(1.0 - abs(cell), mat(FeroFluidSpikiness));
    falloff = pow(1.0 - dot(inArea, inArea), vertex::kRadialMaskPower) * noise;
    return ((falloff * invertBy(mask, mat(FerroFluidSpikeMaskInvert))) * dot(tip, tip));
}

/// The flat puddle's spikes as the root's vertex animation: pushed up, and out by the side
/// mask's bend. The normal stays the mesh's; last frame takes this frame's pose.
public struct VfxFerroFlatSpikes : vertex::IAnim
{
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float2 dist;
        float falloff;
        float height = ferroFlatSpike(v, dist, falloff) * mat(FerroFluidSpikeTopScale);
        float2 centred = toSigned(v.texcoord0().xy);
        float side = saturate(((mat(FerroFluidSpikeSideMask) + -1.0) + dot(centred, centred)) /
                              (mat(FerroFluidSpikeSideMask) + vertex::kSideMaskBias));
        float bend = (side * vertex::kSideBend) * mat(FerroFluidSpikeSideScale) + mat(FerroFluidSpikeTopBend);
        position = float3((position.x * bend) * height + position.x, (position.y * bend) * height + position.y, height + position.z);
    }
};

/// The flat puddle's raw halves, kCount pairs from TEXCOORD8, then sample 0's distortion (xy)
/// and the glow (z): the falloff where the height (before Top Scale) is under Emissive Height
/// Max, to Emissive Decay.
public struct VfxFerroFlatUvs<let kCount : int, let kUv1At : int, let kUv1Of : int> : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        vfxSetColor(v, o);
        VfxActorInstance.raw(v, o);
        windNoisePairs(v, o, 8, kCount, kUv1At, kUv1Of);
        float2 dist;
        float falloff;
        float height = ferroFlatSpike(v, dist, falloff);
        float glow = pow(saturate((height - mat(FerroFluidEmissiveHeightMax)) / -mat(FerroFluidEmissiveHeightMax)) * falloff,
                         mat(FerroFluidEmissiveDecay));
        o.setTexcoord(8 + (kCount + 1) / 2, float4(dist, glow, 0.0));
    }
};
