// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The sun (`gbuffer_light_dir_shadow_cascade`): a directional light (CBLights 0..2)
// shadowed by one cascade of its map (slot 22) and by the cloud layers' shadows
// (slots 142, 143, 238, 239), with skin lit through from the map's depth.
// Samplers: s0 the G-buffer, s1 the map read as depth, s2 the clouds, s3 the
// map's comparison, s4 the depth.

implementing d4_shaders;
using namespace diablo4;
// slangc loses sunlight's members from other files where a file opens it twice, as
// this one does under #if.
using namespace diablo4::sunlight;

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

namespace diablo4::sunlight
{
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
} // namespace diablo4::sunlight
#else
namespace diablo4::sunlight
{
float mapCompare(float2 uv, float depth)
{
    return pass22.SampleCmpLevelZero(passShadowSampler, uv, depth);
}

float mapDepth(float2 uv)
{
    return pass22.SampleLevel(passSampler1, uv, 0.0).x;
}
} // namespace diablo4::sunlight
#endif

namespace diablo4::sunlight
{
/// The cascade's map position of a view-space point: CBOther 6..9.
float4 shadowPosition(float3 p)
{
    return mul(float4x4(gOther[6], gOther[7], gOther[8], gOther[9]), float4(p, 1.0));
}

/// One bilinear compare of the map, @p offset texels from @p base.
float shadowTap(float2 base, float u, float v, float depth)
{
    float2 texelSize = gCommon[1].zw;
    float2 uv = float2((base.x + u) * texelSize.x, (base.y + v) * texelSize.y);
    return mapCompare(uv, depth);
}

/// How lit the map finds @p shadowPos, 0..1: a 5x5 tent filter in nine bilinear
/// compares (MJP's optimised PCF), the weights' sum 144.
float shadow(float4 shadowPos)
{
    float invW = 1.0 / shadowPos.w;
    float2 mapSize = 1.0 / gCommon[1].zw;
    float2 texel = invW * shadowPos.xy * mapSize;
    float depth = invW * shadowPos.z;
    float2 base = floor(texel + 0.5);
    float2 st = saturate(texel + 0.5 - base);
    base = base - 0.5;

    // Each axis: three taps' weights (the middle's 7) and their offsets.
    float2 w0 = 4.0 - st * 3.0;
    float2 w2 = st * 3.0 + 1.0;
    float2 o0 = (3.0 - st * 2.0) / w0 - 2.0;
    float2 o1 = (st + 3.0) * 0.142857149;
    float2 o2 = st / w2 + 2.0;

    float row0 = shadowTap(base, o1.x, o0.y, depth) * 7.0 + shadowTap(base, o0.x, o0.y, depth) * w0.x +
                 shadowTap(base, o2.x, o0.y, depth) * w2.x;
    float row2 = shadowTap(base, o1.x, o2.y, depth) * 7.0 + shadowTap(base, o0.x, o2.y, depth) * w0.x +
                 shadowTap(base, o2.x, o2.y, depth) * w2.x;
    float sides = (shadowTap(base, o0.x, o1.y, depth) * w0.x + shadowTap(base, o2.x, o1.y, depth) * w2.x) * 7.0;
    float centre = shadowTap(base, o1.x, o1.y, depth);
    return (centre * 49.0 + row0 * w0.y + row2 * w2.y + sides) * 0.0069444445;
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
    float strength = gStatic[53].z;
    if (strength < 0.001)
        return 1.0;
    float offset = gStatic[58].z;
    float nearPair = saturate(offset + min(cloudLayer(pass142, 50, p), cloudLayer(pass143, 54, p)));
    float farPair = saturate(offset + min(cloudLayer(pass238, 58, p), cloudLayer(pass239, 62, p)));
    return (farPair - 1.0 + gStatic[69].w * (nearPair - farPair)) * strength + 1.0;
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
    return (e < 0.500678003 ? 0.0 : 1.0) * e;
}

SkinProfile skinProfile(float3 extras)
{
    float bits0 = extras.x * gbuffer::kByteToNibble;
    float bits3 = extras.z * gbuffer::kByteToNibble;
    SkinProfile p;
    p.density = profileScale(frac(bits0) * 7.46666718);
    p.strength = profileScale(frac(bits3) * 4.26666689) * 0.2;
    p.color = gammaDecode(float3(floor(bits0) * gbuffer::kNibbleStep, extras.y, floor(bits3) * gbuffer::kNibbleStep)) * kInvPi;
    return p;
}

/// The light through the skin at one map texel: the depth the map sees past
/// the receiver, in CBOther 1.y's units, falling off as exp(-(t density)^2).
float skinTap(float2 uv, float receiver, float density)
{
    float thickness = max((mapDepth(uv) - receiver) / -gOther[1].y, 0.0);
    float t = thickness * density;
    return exp2(t * t * -1.44269502);
}

/// How much sun reaches through the skin: five taps of the map in a cross
/// around the position pulled in by CBStatic 0.z along the normal.
float skinTransmission(float3 p, float3 N, float3 L, float density)
{
    float4 s = shadowPosition(p - gStatic[0].z * N);
    float invW = 1.0 / s.w;
    float receiver = invW * s.z;
    float2 texel = s.w * gCommon[1].zw;
    float2 centre = invW * s.xy;
    float left = skinTap(float2((s.x - texel.x) * invW, centre.y), receiver, density);
    float up = skinTap(float2(centre.x, (s.y - texel.y) * invW), receiver, density);
    float middle = skinTap(centre, receiver, density);
    float down = skinTap(float2(centre.x, (texel.y + s.y) * invW), receiver, density);
    float right = skinTap(float2((texel.x + s.x) * invW, centre.y), receiver, density);
    return saturate(dot(-N, L) + 0.3) * (up + left + middle + down + right);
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

    float R = h.cosHalfPhi * 0.25 * brdf::hairLobeR(h, width, shift) * brdf::hairFresnel(f0, sqrt(d.VoL * 0.5 + 0.5));
    float3 TT = brdf::hairTransmission(h, width, shift, f0, color) * gStatic[6].z;
    float3 rest = brdf::hairScatterColor(h, d.L, color, luma, px.occlusion) * brdf::hairScatterStrength(px, ramp) *
                  gStatic[6].w;

    float4 rim = gStatic[8];
    float back = pow(saturate(dot(V, -d.L)), rim.y);
    float edge = pow(1.0 - abs(d.NoV), rim.x);
    float always = gStatic[7].w;
    float3 glow = ((rim.w - rim.z) * ramp + rim.z) * pow(color, gStatic[7].x) * (((1.0 - always) * back + always) * edge) *
                  gStatic[6].y;

    float3 lit = radiance * px.occlusion;
    brdf::LightResult o;
    o.specular = max((TT + gStatic[6].x * R) * saturate(dot(h.Vp, d.L)) + glow, 0.0) * lit * gStatic[2].y;
    o.diffuse = max(rest, 0.0) * lit * gStatic[2].x;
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

    float4 window = gCommon[0];
    float fade = (1.0 - saturate((depth - window.z) * window.w)) * saturate((depth - window.x) * window.y);
    float shadow = sunlight::shadow(sunlight::shadowPosition(P));
    shadow = gStatic[53].y * (1.0 - shadow) + shadow;
    // The sun's occlusion is the surface's, the clouds' and the map's at once.
    float occlusion = px.occlusion;
    px.occlusion = min(occlusion, sunlight::clouds(P)) * fade * shadow;

    float4 color = gLights[2];
    brdf::LightDots d = brdf::lightDots(px.normal, V, -gLights[0].xyz);
    brdf::Roughness r = brdf::sphereRoughness(brdf::roughness(px.roughness), d.VoH, 0.0, gLights[1].w);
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
        result = profile.color * fade * color.rgb * (profile.strength * through * gStatic[2].w) + result;
    }
    return float4(result, 0.0);
}
