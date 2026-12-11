// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The mounts' iridescence (`mount_opaque_iridescent`, its alpha test and the pivot
// movement): the mount's surface, its finished albedo turned iridescent.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

// The iridescence's mask (103).
#ifdef D4_VK_BINDINGS
#define D4_MOUNT_ROLE(id) \
    [[vk::binding(D4_VK_T_tex##id, 1)]] Texture2D<float4> tex##id : register(D4_T_tex##id);
#else
#define D4_MOUNT_ROLE(id) \
    Texture2D<float4> tex##id : register(D4_T_tex##id);
#endif
#ifndef D4_T_tex103
#define D4_T_tex103 t0
#endif
D4_MOUNT_ROLE(103)

/// The emissive map on TEXCOORD16's zw, its colour map on 17's xy (16's xy is the
/// iridescence's mask, 17's zw its strength).
public struct MountEmissiveUvsIridescent : IMountEmissiveUvs
{
    public static float4 uvs(D4Interpolants i) { return float4(i.texcoord16().zw, i.texcoord17().xy); }
};

/// A band of a fresnel (on the final normal leant toward the vertex normal) turns the
/// albedo's hue and caps its saturation where the mask and the metal allow, or lays a
/// ramp over it.
public struct MountIridescent<O : IMountOpacity> : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        D4ActorSurface s = MountSurface<O, MountLayout<MountEmissiveUvsIridescent>, HeroFinishNone>.evaluate(i);
        float3 g = i.viewNormal();
        float3 v = normalize(normalize(-i.viewPosition()));

        float inverse = saturate(ceil(mat(IridescentFresnelInverse)));
        float power = (0.330000013 / mat(IridescentFresnelPower) - mat(IridescentFresnelPower)) * inverse + mat(IridescentFresnelPower);
        float3 n = (g - s.viewNormal) * mat(FresnelVertexNormalInfluence) + s.viewNormal;
        float fresnel = saturate(exp2(log2(1.0 - dot(v, normalize(n))) * power));
        fresnel = (fresnel * -2.0 + 1.0) * inverse + fresnel;
        float cut = 1.0 - mat(IridescenceCutoff);
        float edge = cut * 0.5 * mat(IridescenceCutoffContrast);
        float width = (1.0 - mat(IridescenceCutoffContrast)) * cut;
        float lo = heroSmooth01(saturate(((-1.0 - edge) + fresnel) / width));
        float hi = heroSmooth01(saturate((((edge - 1.0) + width) + fresnel) / width));
        float shift = ((mat(IridescenceIntensity) * mat(IridescentFresnelSlope)) * (hi - lo)) *
                      d4Sample(worldDyeMask, i.texcoord17().zw).x;

        float3 hsv = d4RgbToHsv(s.albedo);
        float sat = (min(max(hsv.y, 0.0), mat(IridescentMaximumSaturation)) - hsv.y) * shift + hsv.y;
        float3 irid = d4HsvToRgb(float3(frac(hsv.x + shift), sat, hsv.z));
        float k = d4Sample(tex103, i.texcoord16().xy).x * ((s.metal - 1.0) * mat(IridescentMetalFactor) + 1.0);
        float u = mat(IridescentColorGradientBoost) * shift;
        float3 ramp = d4SampleWith(tex89, rampSampler, float2(u, u)).xyz;
        s.albedo = mat(IridescentColorType) == 1.0 ? lerp(s.albedo, ramp, shift) : lerp(s.albedo, irid, k);
        return s;
    }
};
