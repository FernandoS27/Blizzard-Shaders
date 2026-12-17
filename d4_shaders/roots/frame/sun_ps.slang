// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The sun (`gbuffer_light_dir_shadow_cascade`): a directional light (CBLights 0..2)
// shadowed by one cascade of its map (slot 22) and by the cloud layers' shadows
// (slots 142, 143, 238, 239), with skin lit through from the map's depth.
// Samplers: s0 the G-buffer, s1 the map read as depth, s2 the clouds, s3 the
// map's comparison, s4 the depth.

#include "prelude.slangh"

#ifndef D4_S_passShadow
#define D4_S_passShadow s3
#endif
#ifdef D4_VK_BINDINGS
[[vk::binding(D4_VK_S_passShadow, 2)]]
#endif
SamplerComparisonState passShadowSampler : register(D4_S_passShadow);

// WGSL compares only a texture_depth_2d and MSL only a depth2d, so there the map
// is read through a depth view of the same binding; D3D keeps the game's float4.
#ifdef D4_FL_PORTABLE
#ifndef D4_T_pass22
#define D4_T_pass22 t0
#endif
#ifdef D4_VK_BINDINGS
[[vk::binding(D4_VK_T_pass22, 1)]]
#endif
DepthTexture2D passShadowMap : register(D4_T_pass22);
#endif

namespace diablo4::sunlight
{
/// MJP's 5x5 tent in nine bilinear compares: an axis's outer taps weigh 4 - 3s and
/// 1 + 3s and its middle 7, at (3 - 2s) / w0 - 2, (3 + s) / 7 and s / w2 + 2; the
/// centre weighs 7², and all of them 144.
static const float kTentOuter = 4.0;
static const float kTentSlope = 3.0;
static const float kTentMiddle = 7.0;
static const float kInvTentMiddle = 0.14285715;
static const float kTentCentre = 49.0;
static const float kInvTentSum = 0.0069444445;
/// The clouds' shadow is skipped below this strength.
static const float kMinCloudShadow = 0.001;
/// A profile nibble n is 2^(k n - 1), k these for the density and the strength
/// (a fifth of it); a zero nibble gives 0.5, which counts as none.
static const float kProfileDensityScale = 7.466667;
static const float kProfileStrengthScale = 4.266667;
static const float kProfileStrengthWeight = 0.2;
static const float kProfileNone = 0.500678;
/// -log2(e): exp2(x · this) is exp(-x).
static const float kNegLog2e = -1.442695;
/// Skin lets the sun through from n.l = -0.3 on.
static const float kSkinThroughWrap = 0.3;

#ifdef D4_FL_PORTABLE
// WGSL takes a depth texture's level as an integer, which SampleLevel's isn't.
float depthLevelZero(DepthTexture2D map, SamplerState s, float2 uv)
{
    __target_switch
    {
    case wgsl:
        __intrinsic_asm "textureSampleLevel($0, $1, $2, 0i)";
    default:
        return map.SampleLevel(s, uv, 0.0);
    }
}

float mapCompare(float2 uv, float depth)
{
    return passShadowMap.SampleCmpLevelZero(passShadowSampler, uv, depth);
}

float mapDepth(float2 uv)
{
    return depthLevelZero(passShadowMap, passSampler1, uv);
}
#else
float mapCompare(float2 uv, float depth)
{
    return pass22.SampleCmpLevelZero(passShadowSampler, uv, depth);
}

float mapDepth(float2 uv)
{
    return pass22.SampleLevel(passSampler1, uv, 0.0).x;
}
#endif

/// The cascade's map position of a view-space point: CBOther 6..9.
float4 shadowPosition(float3 p)
{
    return mul(frame::shadowFromView(), float4(p, 1.0));
}

/// One bilinear compare of the map, @p offset texels from @p base.
float shadowTap(float2 base, float u, float v, float depth)
{
    float2 texelSize = frame::shadowTexelSize();
    float2 uv = float2((base.x + u) * texelSize.x, (base.y + v) * texelSize.y);
    return mapCompare(uv, depth);
}

/// How lit the map finds @p shadowPos, 0..1: a 5x5 tent filter in nine bilinear
/// compares (MJP's optimised PCF), the weights' sum 144.
float shadow(float4 shadowPos)
{
    float invW = 1.0 / shadowPos.w;
    float2 mapSize = 1.0 / frame::shadowTexelSize();
    float2 texel = invW * shadowPos.xy * mapSize;
    float depth = invW * shadowPos.z;
    float2 base = floor(texel + 0.5);
    float2 st = saturate(texel + 0.5 - base);
    base = base - 0.5;

    // Each axis: three taps' weights (the middle's 7) and their offsets.
    float2 w0 = kTentOuter - st * kTentSlope;
    float2 w2 = st * kTentSlope + 1.0;
    float2 o0 = (kTentSlope - st * 2.0) / w0 - 2.0;
    float2 o1 = (st + kTentSlope) * kInvTentMiddle;
    float2 o2 = st / w2 + 2.0;

    float row0 = shadowTap(base, o1.x, o0.y, depth) * kTentMiddle + shadowTap(base, o0.x, o0.y, depth) * w0.x +
                 shadowTap(base, o2.x, o0.y, depth) * w2.x;
    float row2 = shadowTap(base, o1.x, o2.y, depth) * kTentMiddle + shadowTap(base, o0.x, o2.y, depth) * w0.x +
                 shadowTap(base, o2.x, o2.y, depth) * w2.x;
    float sides = (shadowTap(base, o0.x, o1.y, depth) * w0.x + shadowTap(base, o2.x, o1.y, depth) * w2.x) * kTentMiddle;
    float centre = shadowTap(base, o1.x, o1.y, depth);
    return (centre * kTentCentre + row0 * w0.y + row2 * w2.y + sides) * kInvTentSum;
}

/// One cloud layer's shadow: its texture over the plane CBOther @p row and
/// @p row + 1 map the view to.
float cloudLayer(Texture2D<float4> layer, int row, float3 p)
{
    float2 uv = mul(float2x4(gOther[row], gOther[row + 1]), float4(p, 1.0));
    return layer.SampleLevel(passSampler2, uv, 0.0).x;
}

/// The clouds' shadow, 1 where there are none: two pairs of layers, each pair's
/// darker one raised by CBStatic 58.z, blended by 69.w and applied by 53.z.
float clouds(float3 p)
{
    float strength = scene::cloudShadowStrength();
    if (strength < kMinCloudShadow)
        return 1.0;
    float offset = scene::cloudShadowLift();
    float nearPair = saturate(offset + min(cloudLayer(pass142, 50, p), cloudLayer(pass143, 54, p)));
    float farPair = saturate(offset + min(cloudLayer(pass238, 58, p), cloudLayer(pass239, 62, p)));
    return (farPair - 1.0 + scene::cloudPairBlend() * (nearPair - farPair)) * strength + 1.0;
}

/// Skin's transmission profile, kept in a surface's extra channels: its colour
/// in RT0.w's and RT3.w's top nibbles and RT2.w (gamma 2.2, over pi), its
/// density and strength in their low nibbles as 2^(k n - 1), a zero nibble none.
struct SkinProfile
{
    float3 color;
    float density;
    float strength;
};

float profileScale(float x)
{
    float e = exp2(x - 1.0);
    return (e < kProfileNone ? 0.0 : 1.0) * e;
}

SkinProfile skinProfile(float3 extras)
{
    float bits0 = extras.x * gbuffer::kByteToNibble;
    float bits3 = extras.z * gbuffer::kByteToNibble;
    SkinProfile p;
    p.density = profileScale(frac(bits0) * kProfileDensityScale);
    p.strength = profileScale(frac(bits3) * kProfileStrengthScale) * kProfileStrengthWeight;
    p.color = gammaDecode(float3(floor(bits0) * gbuffer::kNibbleStep, extras.y, floor(bits3) * gbuffer::kNibbleStep)) * kInvPi;
    return p;
}

/// The light through the skin at one map texel: the depth the map sees past
/// the receiver, in CBOther 1.y's units, falling off as exp(-(t density)^2).
float skinTap(float2 uv, float receiver, float density)
{
    float thickness = max((mapDepth(uv) - receiver) / -frame::shadowDepthRange(), 0.0);
    float t = thickness * density;
    return exp2(t * t * kNegLog2e);
}

/// How much sun reaches through the skin: five taps of the map in a cross
/// around the position pulled in by CBStatic 0.z along the normal.
float skinTransmission(float3 p, float3 N, float3 L, float density)
{
    float4 s = shadowPosition(p - scene::skinShadowInset() * N);
    float invW = 1.0 / s.w;
    float receiver = invW * s.z;
    float2 texel = s.w * frame::shadowTexelSize();
    float2 centre = invW * s.xy;
    float left = skinTap(float2((s.x - texel.x) * invW, centre.y), receiver, density);
    float up = skinTap(float2(centre.x, (s.y - texel.y) * invW), receiver, density);
    float middle = skinTap(centre, receiver, density);
    float down = skinTap(float2(centre.x, (texel.y + s.y) * invW), receiver, density);
    float right = skinTap(float2((texel.x + s.x) * invW, centre.y), receiver, density);
    return saturate(dot(-N, L) + kSkinThroughWrap) * (up + left + middle + down + right);
}

/// Hair in the sun: the local lights' lobes at the plain alpha's width, R without
/// their back-scatter term, and a rim added to the specular: CBStatic 8 lights
/// grazing views (pow(1 - |n.v|, 8.x)) and, unless 7.w, back-lit ones
/// (pow(saturate(-v.l), 8.y)), coloured by 8.zw blended by the luma ramp.
brdf::LightResult shadeHair(D4GBufferPixel px, float3 V, brdf::LightDots d, brdf::Roughness r, float3 radiance, float f0)
{
    float shift = px.tangentParameter;
    float width = r.a;
    brdf::HairAngles h = brdf::hairAngles(px.tangent, V, d.L);
    float3 color = px.diffuseColor;
    float luma = lumaRec709(color);
    float ramp = brdf::hairLumaRamp(luma);

    float R = h.cosHalfPhi * brdf::kHairRWeight * brdf::hairLobeR(h, width, shift) * brdf::hairFresnel(f0, sqrt(d.VoL * 0.5 + 0.5));
    float3 TT = brdf::hairTransmission(h, width, shift, f0, color) * scene::hairTransmissionScale();
    float3 rest = brdf::hairScatterColor(h, d.L, color, luma, px.occlusion) * brdf::hairScatterStrength(px, ramp) *
                  scene::hairScatterScale();

    float4 rim = scene::hairRim();
    float back = pow(saturate(dot(V, -d.L)), rim.y);
    float edge = pow(1.0 - abs(d.NoV), rim.x);
    float always = scene::hairRimAlways();
    float3 glow = ((rim.w - rim.z) * ramp + rim.z) * pow(color, scene::hairAlbedoPower()) * (((1.0 - always) * back + always) * edge) *
                  scene::hairRimScale();

    float3 lit = radiance * px.occlusion;
    brdf::LightResult o;
    o.specular = max((TT + scene::hairReflectionScale() * R) * saturate(dot(h.Vp, d.L)) + glow, 0.0) * lit * scene::specularScale();
    o.diffuse = max(rest, 0.0) * lit * scene::diffuseScale();
    return o;
}
} // namespace diablo4::sunlight

/// The sun. CBCommon 0 is the cascade's depth window (in from x over 1 / y, out
/// from z over 1 / w), 1.zw the map's texel size; CBStatic 53.y is 1 - the
/// shadow's strength.
[shader("fragment")]
public float4 light_sun_ps_main(Interpolants i) : SV_Target
{
    float2 uv = i.texcoord0().xy;
    D4GBufferPixel px = gbuffer::readGBuffer(uv);
    float3 P = gbuffer::viewPositionFromDepth(uv, pass39.SampleLevel(passSampler4, uv, 0.0).x);
    float3 V = normalize(-P);
    float depth = -P.z;

    float4 window = frame::cascadeWindow();
    float fade = (1.0 - saturate((depth - window.z) * window.w)) * saturate((depth - window.x) * window.y);
    float shadow = sunlight::shadow(sunlight::shadowPosition(P));
    shadow = scene::sunShadowFloor() * (1.0 - shadow) + shadow;
    // The sun's occlusion is the surface's, the clouds' and the map's at once.
    float occlusion = px.occlusion;
    px.occlusion = min(occlusion, sunlight::clouds(P)) * fade * shadow;

    float4 color = frame::sunColor();
    brdf::LightDots d = brdf::lightDots(px.normal, V, -frame::sunDirection());
    brdf::Roughness r = brdf::sphereRoughness(brdf::roughness(px.roughness), d.VoH, 0.0, frame::sunSinAlphaSoft());
    brdf::LightResult o;
    [branch]
    if (px.model == gbuffer::ShadingModel.Hair)
        o = sunlight::shadeHair(px, V, d, r, color.rgb, px.specularColor.r);
    else
        o = brdf::shadeSurface(px, V, d, r, color.rgb, px.specularColor);
    float3 result = (px.model == gbuffer::ShadingModel.Profiled ? color.w : 1.0) * o.specular + o.diffuse;

    if (px.model == gbuffer::ShadingModel.Skin)
    {
        sunlight::SkinProfile profile = sunlight::skinProfile(px.extras);
        float through = sunlight::skinTransmission(P, px.normal, d.L, profile.density);
        result = profile.color * fade * color.rgb * (profile.strength * through * scene::transmissionScale()) + result;
    }
    return float4(result, 0.0);
}
