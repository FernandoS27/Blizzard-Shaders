// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The mounts' iridescence (`mount_opaque_iridescent`, its alpha test and the pivot
// movement): the mount's surface, its finished albedo turned iridescent.

#include "prelude.slangh"
__include "graphs/actor/mount/mount";

/// The emissive map on TEXCOORD16's zw, its colour map on 17's xy (16's xy is the
/// iridescence's mask, 17's zw its strength).
public struct MountEmissiveUvsIridescent : IMountEmissiveUvs
{
    public static float4 uvs(Interpolants i) { return float4(i.texcoord16().zw, i.texcoord17().xy); }
};

struct MountIridescentUvs
{
    float2 mountIridescenceMask, worldDyeMask;
    [ForceInline] __init(Interpolants i)
    {
        mountIridescenceMask = i.texcoord16().xy;
        worldDyeMask = i.texcoord17().zw;
    }
};

/// A band of a fresnel (on the final normal leant toward the vertex normal) turns the
/// albedo's hue and caps its saturation where the mask and the metal allow, or lays a
/// ramp over it.
public struct MountIridescent<O : IMountOpacity> : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        MountIridescentUvs uv = MountIridescentUvs(i);
        actor::Surface s = MountSurface<O, MountLayout<MountEmissiveUvsIridescent>, HeroFinishNone>.evaluate(i);
        actor::Pixel px = actor::Pixel(i);

        float inverse = asSwitch(mat(IridescentFresnelInverse));
        float power = actor::iridescentPower(mat(IridescentFresnelPower), inverse);
        float3 n = (px.geomNormal - s.viewNormal) * mat(FresnelVertexNormalInfluence) + s.viewNormal;
        float fresnel = saturate(powExp2(1.0 - dot(px.viewVec, normalize(n)), power));
        fresnel = invertBy(fresnel, inverse);
        float cut = 1.0 - mat(IridescenceCutoff);
        float edge = cut * 0.5 * mat(IridescenceCutoffContrast);
        float width = (1.0 - mat(IridescenceCutoffContrast)) * cut;
        float lo = smoothCurve(saturate(((-1.0 - edge) + fresnel) / width));
        float hi = smoothCurve(saturate((((edge - 1.0) + width) + fresnel) / width));
        float shift = ((mat(IridescenceIntensity) * mat(IridescentFresnelSlope)) * (hi - lo)) *
                      sampleMap(worldDyeMask, uv.worldDyeMask).x;

        float3 hsv = rgbToHsv(s.albedo);
        float sat = (min(max(hsv.y, 0.0), mat(IridescentMaximumSaturation)) - hsv.y) * shift + hsv.y;
        float3 irid = hsvToRgb(float3(frac(hsv.x + shift), sat, hsv.z));
        float k = sampleMap(actor::mountIridescenceMaskMap, uv.mountIridescenceMask).x * ((s.metal - 1.0) * mat(IridescentMetalFactor) + 1.0);
        float u = mat(IridescentColorGradientBoost) * shift;
        float3 ramp = sampleMapWith(actor::colorRampMap, rampSampler, float2(u, u)).xyz;
        s.albedo = mat(IridescentColorType) == IridescentColor.Ramp ? lerp(s.albedo, ramp, shift) : lerp(s.albedo, irid, k);
        return s;
    }
};
