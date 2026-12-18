// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The vertex halves of the uber model surfaces' forward forms that the G-buffer's graphs
// (graphs/vertex/vfx/uvs.slang, wind_noise.slang) do not cover (V5 round 3, fork V1).

#include "prelude.slangh"
__include "graphs/vertex/env/prop_motion";
__include "graphs/vertex/vfx/uvs";

namespace diablo4::vertex
{
/// The `MM_3noise` wave's rate along its summed height.
static const float kThreeNoiseWaveRate = 0.6;
/// The tornado's bend: its step either side, in texels of texture 97 (the game's 16.67).
static const float kTornadoStepTexels = asfloat(0x41855556u);

/// windNoiseDisplace (nodes/vertex/wind.slang) with its mask scaled by @p maskScale; at 1 the
/// two are the same.
void windNoiseDisplaceScaled<S : IWindNoiseSpace>(VertexIn v, float3 tangent, float3 normal, int noise4, int noise3,
                                                  int mask, float maskScale, inout float3 position)
{
    float3 offset = float3(mat(WorldXOffsetVertexAnim), mat(WorldYOffsetVertexAnim), mat(WorldZOffsetVertexAnim));
    offset = mat(ZSwitchActorOffsetSpace) == OffsetSpace.Object ? offset : S.toObject(v, offset);
    float2 wind = normalize(S.toObject(v, scene::worldWind()) + vertex::kWindNudge).xy * mat(WindDirectionOffsetMetersVertexAnim);
    float3 centre = float3(offset.xy + wind, offset.z);

    float mode = mat(VertexMoveDirection);
    float3 dir = mode == MoveDirection.Normal ? normal
               : mode == MoveDirection.Tangent ? tangent
               : mode == MoveDirection.VertexColor ? v.color0().xyz * 2.0 - 1.0
               : normal;
    float3 reach = dir * mat(VertexNormalOffsetIntensityVertexAnimation);
    float3 low = matOn(VertexNormalClampMinTo0VertexAnim) ? float3(0.0, 0.0, 0.0) : centre - reach;

    float noise = saturate((vertex::noise4Map.SampleLevel(d4Sampler1, windNoiseUv(v, mat(ZSwitchUVsetsNoise4), noise4), 0.0).x *
                            mat(NoiseMultiplyContrastFactorVertexAnimation)) *
                           vertex::noise3Map.SampleLevel(d4Sampler1, windNoiseUv(v, mat(ZSwitchUVsetsNoise3), noise3), 0.0).x);
    float windMask = vertex::maskMap.SampleLevel(d4Sampler0, windNoiseUv(v, mat(ZSwitchUVsetsMask1), mask), 0.0).x * maskScale;
    position = (((centre + reach) - low) * noise + low) * windMask + position;
}

/// windNoisePair with the uv1 pairs' transforms four bits each (seven fit), and a uv0 pair's
/// transform its index less the @p shiftAt pairs before it (the uv1 pairs that take no
/// transform's place).
[ForceInline]
float2 vfxListPair(VertexIn v, int pair, int uv1At, int uv1Of, int shiftAt)
{
    uint below = (1u << uint(pair)) - 1u;
    if (((uv1At >> pair) & 1) != 0)
        return uvTransform((uv1Of >> (4 * int(countbits(uint(uv1At) & below)))) & 15, v.texcoord1().xy);
    return uvTransform(pair - int(countbits(uint(shiftAt) & below)), v.texcoord0().xy);
}
} // namespace diablo4::vertex

/// `vfx_actor_blend_unique_waterfall`: VertexWindNoise masked by the vertex colour's red too
/// where Use Vertex Red for Vert Anim Mask is on.
public struct VertexWindNoiseRedMask<F : IWindNoiseFrame, let kNoise4 : int, let kNoise3 : int, let kMask : int>
    : vertex::IAnim
{
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float red = matOn(UseVertexRedForVertAnimMask) ? v.color0().x : 1.0;
        vertex::windNoiseDisplaceScaled<WindNoiseDrawSpace>(v, F.tangent(v, last), normal, kNoise4, kNoise3, kMask, red,
                                                            position);
    }
};

/// `_velocityOffset`: the wind (VertexWindNoise), then the vertex trailed behind the actor's
/// velocity, by the vertex colour's red and Velocity Offset Multiplier.
public struct VertexWindNoiseVelocity<F : IWindNoiseFrame, let kNoise4 : int, let kNoise3 : int, let kMask : int>
    : vertex::IAnim
{
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        VertexWindNoise<F, kNoise4, kNoise3, kMask>.displace(v, last, position, normal);
        float3 trail = mul(draw::objectFromWorldRotation(), actor::effectVelocity()) * v.color0().x;
        position = position - trail * mat(VelocityOffsetMultiplier);
    }
};

/// VertexInariusNoise (graphs/vertex/env/prop_motion.slang) with texture 99 read through
/// transform kNoise3 and texture 100 through kNoise4 (there 0 and 1): the Inarius forms.
public struct VertexInariusNoiseAt<let kNoise3 : int, let kNoise4 : int> : vertex::IAnim
{
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float4 color = v.color0();
        float alpha = (color.x * vertex::kInariusAlphaScale) * color.z;
        float offU = (alpha * mat(Alpha1UMultOffset)) * mat(Alpha1UOffset);
        float offV = (alpha * mat(Alpha1VMultOffset)) * mat(Alpha1VOffset);
        float2 scale = float2(mat(UvScaleGlobalU), mat(UvScaleGlobalV));
        float2 at3 = vertex::switchedUv(v, mat(ZSwitchUVsetsNoise3), kNoise3) * scale;
        float dirOffset = mat(VertAnimInariusNoise3DirOffset);
        float size = vertex::noise3Map.SampleLevel(d4Sampler0, float2((at3.x + offU) + dirOffset, (at3.y + offV) + dirOffset), 0.0).x;
        float2 at4 = vertex::switchedUv(v, mat(ZSwitchUVsetsNoise4), kNoise4) * scale;
        float mag = mat(VertAnimInariusNoise4MagOffset);
        float3 noiseAt = (mat(VertAnimInarius3dNoiseScaleFreq) * position + (mat(VertAnimSpeed) * 0.5) * scene::time()) +
                         mat(VertAnimInarius3dNoiseOffset);
        float noiseZ = vertex::noise4Map.SampleLevel(d4Sampler0,
                                          float2(((at4.x + vertex::kInariusZOffsetU) + mag) + offU, ((at4.y + vertex::kInariusZOffsetV) + offV) + mag), 0.0).x;
        float noiseY = vertex::noise4Map.SampleLevel(d4Sampler0,
                                          float2(((at4.x + vertex::kInariusYOffsetU) + mag) + offU, ((at4.y + vertex::kInariusYOffsetV) + offV) + mag), 0.0).x;
        float noiseX = vertex::noise4Map.SampleLevel(d4Sampler0, float2((mag + at4.x) + offU, (offV + at4.y) + mag), 0.0).x;
        float twice = size * 2.0;
        float high = ((twice + -1.0) / (vertex::kInariusHighBase - size * vertex::kInariusHighSlope)) * 0.5 + 0.5;
        float low = (twice / (size * vertex::kInariusLowSlope + vertex::kInariusLowBase)) * 0.5;
        float amount = mat(VertAnimNoiseIntensity) * ((size >= 0.5 ? high : low) + -0.5);
        float3 texDir = normalize(float3(noiseX, noiseY, noiseZ)) + -0.5;
        float3 noiseDir = normalize(float3(vertex::valueNoiseDiagonal(noiseAt.x), vertex::valueNoiseDiagonal(noiseAt.y),
                                           vertex::valueNoiseDiagonal(noiseAt.z))) + -0.5;
        float3 blended = (noiseDir * mat(VertAnimNoiseIntensity23dMult) + mat(VertAnimNoiseIntensity2TextureMult) * texDir) * 2.0;
        float strength = mat(VertAnimNoiseIntensity2);
        float3 push = float3((strength * amount) * blended.x, (strength * blended.y) * amount, (strength * blended.z) * amount);
        float3 unitN = normalize(v.normal().xyz);
        float across = dot(normalize(push), float3(unitN.y * unitN.x, -(unitN.z * unitN.z) - unitN.x * unitN.x,
                                                   unitN.z * unitN.y));
        float mask = saturate(pow(abs(across), mat(VertexAnimDotMaskPower)) - mat(VertexAnimDotMask));
        float method = mat(VertexAnimationPushNoiseOrPushNormal);
        float3 along = method == PushDirection.Noise ? push
                     : method == PushDirection.Normal ? float3((unitN.x * amount) * mat(VertexAnimModelSpaceNormalMultX),
                                              (unitN.y * amount) * mat(VertexAnimModelSpaceNormalMultY),
                                              (unitN.z * amount) * mat(VertexAnimModelSpaceNormalMultZ))
                                     : float3(0.0, 0.0, 0.0);
        position = along * mask + position;
    }
};

/// `MM_3noise_..._skinEnabled_twoSided`: VertexInariusNoiseAt's push with no curve, offsets or
/// mask (texture 99 sets its size straight, one read of texture 100 and the value noise of
/// the doubled point its direction), a sine wave along x over the point's summed height
/// and the appearance's wind brought into the object, all by the vertex alpha.
public struct VertexThreeNoise<let kNoise3 : int, let kNoise4 : int> : vertex::IAnim
{
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float drift = (mat(VertAnimSpeed) * 0.5) * scene::time();
        float3 noiseAt = position * 2.0 + drift;
        float3x4 world = draw::world();
        float3 turned = mul(float3x3(world[0].xyz, world[1].xyz, world[2].xyz), position);
        float tex = vertex::noise4Map.SampleLevel(d4Sampler0, vertex::switchedUv(v, mat(ZSwitchUVsetsNoise4), kNoise4), 0.0).x;
        float3 texDir = normalize(float3(tex, tex, tex)) + -0.5;
        float3 noiseDir = normalize(float3(vertex::valueNoiseDiagonal(noiseAt.x), vertex::valueNoiseDiagonal(noiseAt.y),
                                           vertex::valueNoiseDiagonal(noiseAt.z))) + -0.5;
        float size = vertex::noise3Map.SampleLevel(d4Sampler0, vertex::switchedUv(v, mat(ZSwitchUVsetsNoise3), kNoise3), 0.0).x;
        float amount = mat(VertAnimNoiseIntensity) * (size + -0.5);
        float3 blended = (noiseDir * mat(VertAnimNoiseIntensity23dMult) + mat(VertAnimNoiseIntensity2TextureMult) * texDir) * 2.0;
        float3 push = (mat(VertAnimNoiseIntensity2) * amount) * blended;
        float3 unitN = normalize(v.normal().xyz);
        float method = mat(VertexAnimationPushNoiseOrPushNormal);
        float3 along = method == PushDirection.Noise ? push
                     : method == PushDirection.Normal ? float3((unitN.x * amount) * mat(VertexAnimModelSpaceNormalMultX),
                                              (unitN.y * amount) * mat(VertexAnimModelSpaceNormalMultY),
                                              (unitN.z * amount) * mat(VertexAnimModelSpaceNormalMultZ))
                                     : float3(0.0, 0.0, 0.0);
        float height = (((world[1].w + position.z) + world[2].w) + turned.y) + turned.z;
        float phase = ((height + actor::animSeed() * mat(RandomRange)) + drift * 2.0) * vertex::kThreeNoiseWaveRate;
        float wave = mat(VertAnimWaveAmp) * (sin(phase) + mat(VertAnimWaveBias));
        float2 wind = last ? appearance::lastWind() : appearance::wind();
        float3x3 toObject = draw::objectFromWorldRotation();
        float3 blow = float3(mad(toObject[0].y, wind.y, toObject[0].x * wind.x),
                             mad(toObject[1].y, wind.y, toObject[1].x * wind.x),
                             mad(toObject[2].y, wind.y, toObject[2].x * wind.x));
        float weight = v.color0().w;
        position = float3(((along.x + wave) + blow.x) * weight, (along.y + blow.y) * weight, (along.z + blow.z) * weight) +
                   position;
    }
};

/// `..._simpleLighting_vertexAnim_skinEnabled_tornado`: texture 99 on uv1 (through kHeight),
/// read as a height kTornadoStepTexels of texture 97's texels either side, bends the normal by
/// Normal 1 Power. The vertex moves along its unbent normal between -reach (or 0) and +reach
/// by the wind noise (texture 100 on uv1 through kNoise4, with contrast, times the height),
/// masked by texture 108 (through kMask). The normal passed on is the bent one plus the unbent
/// one in x and y, the bent one's alone in z.
public struct VertexTornado<F : IWindNoiseFrame, let kHeight : int, let kNoise4 : int, let kMask : int> : vertex::IAnim
{
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        uint width, height;
        vertex::noiseMap.GetDimensions(width, height);
        float2 step = float2(vertex::kTornadoStepTexels / float(int(width)), vertex::kTornadoStepTexels / float(int(height)));
        float2 at = uvTransform(kHeight, v.texcoord1().xy);
        float up = vertex::noise3Map.SampleLevel(d4Sampler1, float2(at.x, at.y + step.y), 0.0).x;
        float right = vertex::noise3Map.SampleLevel(d4Sampler1, float2(at.x + step.x, at.y), 0.0).x;
        float left = vertex::noise3Map.SampleLevel(d4Sampler1, float2(at.x - step.x, at.y), 0.0).x;
        float down = vertex::noise3Map.SampleLevel(d4Sampler1, float2(at.x, at.y - step.y), 0.0).x;
        float2 slope = float2(up - down, right - left) * mat(Normal1Power);
        float3 bend = normalize(float3(1.0 - slope.x, 1.0 - slope.y, 1.0));
        float3 tangent = F.tangent(v, last);
        float3 bitangent = cross(normal, tangent) * v.tangent().w;
        float3 bent = normalize(float4(mul(bend, float3x3(tangent, bitangent, normal)), 0.0)).xyz;

        float noise = saturate((vertex::noise4Map.SampleLevel(d4Sampler1, uvTransform(kNoise4, v.texcoord1().xy), 0.0).x *
                                mat(NoiseMultiplyContrastFactorVertexAnimation)) *
                               vertex::noise3Map.SampleLevel(d4Sampler1, at, 0.0).x);
        float3 reach = normal * mat(VertexNormalOffsetIntensityVertexAnimation);
        float3 low = matOn(VertexNormalClampMinTo0VertexAnim) ? float3(0.0, 0.0, 0.0) : -reach;
        float windMask = vertex::maskMap.SampleLevel(d4Sampler0, windNoiseUv(v, mat(ZSwitchUVsetsMask1), kMask), 0.0).x;
        position = ((reach - low) * noise + low) * windMask + position;
        normal = float3(bent.xy + normal.xy, bent.z);
    }
};

/// VfxActorMovedSpace with S's normal unbent: the tornado's fresnel.
public struct VfxActorMovedPointSpace<S : IVfxActorSpace, A : vertex::IAnim> : IVfxActorSpace
{
    public static float3x4 world(VertexIn v) { return S.world(v); }
    public static float3 position(VertexIn v) { return VfxActorMovedSpace<S, A>.position(v); }
    public static float3 normal(VertexIn v) { return S.normal(v); }
    public static void raw(VertexIn v, inout Interpolants o) { S.raw(v, o); }
};

/// VfxActorListUvs with R's raw halves in place of the space's, and the pairs from TEXCOORD
/// kFirst: R's raw values, kCount pairs as vfxListPair reads kUv1At, kUv1Of and kShiftAt, then
/// F's fresnel of S's vertex in the interpolant after them.
public struct VfxActorRawListUvs<S : IVfxActorSpace, R : IWindNoiseRaw, F : IVfxVertexFresnel, let kFirst : int,
                                 let kCount : int, let kUv1At : int, let kUv1Of : int, let kShiftAt : int>
    : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        vfxSetColor(v, o);
        R.raw(v, o);
        for (int j = 0; j < kCount; j += 2)
        {
            float2 second = j + 1 < kCount ? vertex::vfxListPair(v, j + 1, kUv1At, kUv1Of, kShiftAt) : float2(0.0, 0.0);
            windNoiseSetTexcoord(o, kFirst + j / 2, float4(vertex::vfxListPair(v, j, kUv1At, kUv1Of, kShiftAt), second));
        }
        float facing = vfxVertexFacing(S.world(v), S.position(v), S.normal(v));
        o.setTexcoord(kFirst + (kCount + 1) / 2, F.value(facing));
    }
};

/// The tornado: the skinned dissolve value alone.
public struct VfxSkinnedRaw : IWindNoiseRaw
{
    public static void raw(VertexIn v, inout Interpolants o) { VfxActorSkinnedSpace.raw(v, o); }
};

/// `DEPRECATED_..._cylindricalUV`: the skinned dissolve value, the object-space point at TEXCOORD7.
public struct VfxSkinnedPositionRaw : IWindNoiseRaw
{
    public static void raw(VertexIn v, inout Interpolants o)
    {
        VfxActorSkinnedSpace.raw(v, o);
        o.setTexcoord7(v.position());
    }
};

/// The Inarius and `MM_3noise` forms: the skinned dissolve value, the object-space normal at
/// TEXCOORD8.
public struct VfxSkinnedNormalRaw : IWindNoiseRaw
{
    public static void raw(VertexIn v, inout Interpolants o)
    {
        VfxActorSkinnedSpace.raw(v, o);
        o.setTexcoord8(float4(v.normal().xyz, 0.0));
    }
};

/// `MM_inarius_uvScale_3noise`: VfxSkinnedPositionRaw and the object-space normal at TEXCOORD9.
public struct VfxSkinnedPositionNormalRaw : IWindNoiseRaw
{
    public static void raw(VertexIn v, inout Interpolants o)
    {
        VfxSkinnedPositionRaw.raw(v, o);
        o.setTexcoord9(float4(v.normal().xyz, 0.0));
    }
};

/// The `_noise_directional` forms: VfxSkinnedPositionRaw, uv0 at TEXCOORD8 and uv1 at 9.
public struct VfxSkinnedPositionUvsRaw : IWindNoiseRaw
{
    public static void raw(VertexIn v, inout Interpolants o)
    {
        VfxSkinnedPositionRaw.raw(v, o);
        o.setTexcoord8(float4(v.texcoord0().xy, 0.0, 0.0));
        o.setTexcoord9(float4(v.texcoord1().xy, 0.0, 0.0));
    }
};

/// The skinned `_twoUVs` forms: the skinned dissolve value, uv0 at TEXCOORD7 and uv1 at 8.
public struct VfxSkinnedUv01Raw : IWindNoiseRaw
{
    public static void raw(VertexIn v, inout Interpolants o)
    {
        VfxActorSkinnedSpace.raw(v, o);
        o.setTexcoord7(float4(v.texcoord0().xy, 0.0, 0.0));
        o.setTexcoord8(float4(v.texcoord1().xy, 0.0, 0.0));
    }
};

/// The instanced `_twoUVs` and flipbook forms: the instance's dissolve value (TEXCOORD17.z),
/// uv0 at TEXCOORD7, uv1 at 8, and the effect's values (TEXCOORD16) at 9.
public struct VfxInstanceUv01Raw : IWindNoiseRaw
{
    public static void raw(VertexIn v, inout Interpolants o)
    {
        o.setTexcoord3(float4(v.texcoord17().z, 0.0, 0.0, 0.0));
        o.setTexcoord7(float4(v.texcoord0().xy, 0.0, 0.0));
        o.setTexcoord8(float4(v.texcoord1().xy, 0.0, 0.0));
        o.setTexcoord9(v.texcoord16());
    }
};
