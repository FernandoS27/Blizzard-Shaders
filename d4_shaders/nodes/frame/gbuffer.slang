// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The G-buffer as the frame's programs read it back, and the view position
// rebuilt from depth.
//
// A frame program reads the four targets by their engine slots, all at
// passSampler0:
//   slot 1 (RT0)  w: one half of a tangent, or two nibbles of a profile
//   slot 6 (RT1)  xy: the view-space normal (spheremap), w: the shading model / 3
//   slot 4 (RT2)  x: roughness, y: metalness (top 3 bits) and reflectance (low 5),
//                 z: occlusion, w: the tangent's other half or a profile value
//   slot 5 (RT3)  rgb: albedo, w: the model's parameter or two profile nibbles
// and the depth (slot 39) with whichever sampler its pass gives it.

#include "prelude.slangh"

namespace diablo4::gbuffer
{
/// The shading models RT1.w selects (a third of the id, below 4) and the profiled
/// ones a standard surface's extra channels make.
public enum ShadingModel : uint
{
    Standard = 0,
    /// F0 fixed at 0.028; the lights wrap its n.l by CBStatic 3.y.
    Skin = 1,
    /// GGX stretched along a tangent by RT3.w.
    Anisotropic = 2,
    /// Marschner-style hair along a tangent, shifted by RT3.w; its metalness bits
    /// hold the multiple-scattering strength instead.
    Hair = 3,
    /// A standard surface with a profile in its extra channels: Profiled where RT2.w
    /// is 0, whose specular a light may scale by a factor of its own; ProfiledFull
    /// otherwise.
    Profiled = 4,
    ProfiledFull = 5,
}

/// The spheremap's scale: the encoding is 4 across, and f / 4 its squared radius.
static const float kSpheremapScale = 4.0;
static const float kSpheremapQuarter = 0.25;
/// RT1.w holds the shading model over 3.
static const float kShadingIdScale = 3.0;
/// RT2.y's byte: the top three bits over 7, the low five over 32 (255 / 32 = 7.96875).
static const float kMetalBitsScale = 7.96875;
static const float kInvMetalSteps = 0.14285715;
/// The dielectric's F0 is 0.16 reflectance², its five bits read as n / 31; skin's is fixed.
public static const float kReflectanceToF0 = 0.17048906;
public static const float kSkinF0 = 0.028;

/// RT1.xy's spheremap back to a unit vector.
public float3 decodeSpheremap(float2 encoded)
{
    float2 e = encoded * kSpheremapScale - 2.0;
    float f = dot(e, e);
    float s = sqrt(max(1.0 - f * kSpheremapQuarter, 0.0));
    return float3(s * e.x, s * e.y, 1.0 - f * 0.5);
}

/// The top nibble of an 8-bit channel, 0..15.
public float topNibble(float channel) { return floor(channel * kByteToNibble); }

public D4GBufferPixel decodeGBuffer(float4 rt0, float4 rt1, float4 rt2, float4 rt3)
{
    D4GBufferPixel px;
    px.albedo = rt3.rgb;
    px.normal = decodeSpheremap(rt1.xy);
    px.roughness = rt2.x;
    px.occlusion = rt2.z;
    px.extras = float3(rt0.w, rt2.w, rt3.w);

    // A standard surface carrying anything in its extra channels is a profiled one.
    px.model = ShadingModel(uint(int(rt1.w * kShadingIdScale)));
    float profile = (topNibble(rt3.w) + topNibble(rt0.w)) * kNibbleStep + rt2.w;
    if (px.model == ShadingModel.Standard && profile > 0.0)
        px.model = rt2.w == 0.0 ? ShadingModel.Profiled : ShadingModel.ProfiledFull;  // a colour, not a switch

    float bits = rt2.y * kMetalBitsScale;
    px.metal = floor(bits) * kInvMetalSteps;
    px.reflectance = frac(bits);

    px.tangent = float3(0.0, 0.0, 0.0);
    px.tangentParameter = 0.0;
    if (px.model == ShadingModel.Anisotropic || px.model == ShadingModel.Hair)
    {
        px.tangent = decodeSpheremap(float2(rt0.w, rt2.w));
        px.tangentParameter = rt3.w;
    }

    float dielectric = px.model == ShadingModel.Skin ? kSkinF0 : px.reflectance * px.reflectance * kReflectanceToF0;
    float metal = px.model == ShadingModel.Hair ? 0.0 : px.metal;
    px.diffuseColor = px.albedo - metal * px.albedo;
    px.specularColor = (px.albedo - dielectric) * metal + dielectric;
    return px;
}

/// The four targets at @p uv, decoded.
public D4GBufferPixel readGBuffer(float2 uv)
{
    return decodeGBuffer(pass1.Sample(passSampler0, uv), pass6.Sample(passSampler0, uv),
                           pass4.Sample(passSampler0, uv), pass5.Sample(passSampler0, uv));
}

/// The view-space position of the pixel at @p uv with device depth @p depth.
/// CBStatic 49 and 50 carry the projection's depth terms and its inverse focal
/// lengths: (-P32 s, -P22, 1/P00, 1/P11) and (P23, P33 s, P20, P21).
public float3 viewPositionFromDepth(float2 uv, float depth)
{
    float4 r49 = scene::unprojectA(), r50 = scene::unprojectB();
    float z = (-r49.x - r50.y * depth) / (r50.x * depth + r49.y);
    float2 ndc = float2(toSigned(uv.x), 1.0 - uv.y * 2.0);
    float w = -z;
    return float3((ndc.x * w - r50.z * z) * r49.z, (ndc.y * w - r50.w * z) * r49.w, z);
}
} // namespace diablo4::gbuffer

/// What a frame program reads of one G-buffer pixel.
public struct D4GBufferPixel
{
    public float3 albedo;
    /// View space, unit.
    public float3 normal;
    public float roughness;
    /// RT2.y's top three bits, 0..1 (hair's multiple-scattering strength).
    public float metal;
    /// RT2.y's low five bits as a fraction of 32.
    public float reflectance;
    public float occlusion;
    public gbuffer::ShadingModel model;
    /// The raw extra channels (RT0.w, RT2.w, RT3.w).
    public float3 extras;
    /// Anisotropic and hair: the tangent in view space, from (RT0.w, RT2.w), and
    /// RT3.w (the anisotropy, the hair's shift). Zero for the other models.
    public float3 tangent;
    public float tangentParameter;
    /// Albedo less its metal part (hair counts none).
    public float3 diffuseColor;
    /// F0, the dielectric's blended to the albedo by metalness.
    public float3 specularColor;
};

