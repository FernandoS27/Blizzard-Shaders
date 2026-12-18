// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `vfxSchool_simpleFire_additive_hellgate_blizzcon2019` (V5 round 3, fork H): a model's fire
// that grows with its age. The albedo recoloured in HSV, glowing and fading in by the flame mask
// as the age lets it, both cut by a fresnel off the normal map where `fresnel`; the world
// position line's form fades it in up the world's height as the fire grows.
// Root: roots/vfx/particle_ps.slang.

#include "prelude.slangh"

/// Where the school fire's vertex program leaves the maps' UV (TEXCOORD7.xy) and the flame
/// mask's (zw).
public struct VfxSchoolFireUvs
{
    [ForceInline] public static float2 maps(Interpolants i) { return i.texcoord7().xy; }
    [ForceInline] public static float2 mask(Interpolants i) { return i.texcoord7().zw; }
};

/// The fire's fresnel off the normal map: one less the facing (less its back side's where
/// Fresnel Double Sided), raised to Fresnel Power, by Fresnel Slope, inverted by Fresnel Inverse.
float vfxSchoolFireFresnel(Interpolants i)
{
    float3 n = tangentToView(unpackNormal(sampleMap(normal, VfxSchoolFireUvs.maps(i)).xy), i);
    // The game normalizes the unit view direction once more.
    float facing = dot(normalize(normalize(-i.viewPosition())), normalize(n));
    float twoSided = matOff(FresnelDoubleSided) ? 0.0 : 1.0;
    float rim = (1.0 - facing) - (abs(facing) - facing) * twoSided;
    return invertBy(saturate(powExp2(rim, mat(FresnelPower)) * mat(FresnelSlope)), saturate(ceil(mat(FresnelInverse))));
}

/// The school fire: the albedo's hue, saturation and value offset by HSV_HueShift, Saturation
/// and Value, the value by color tint; glowing by the flame mask (by emissive multiplier) as far
/// as the age (by Speed, at most Maximum) has grown it. Its alpha the grown mask by Alpha
/// Multipler raised to alpha power; where kLine, faded in under a line that rises from Env World
/// Position Line Low Height to Line Height as the fire grows, Low Width either side of it.
public struct VfxSchoolFire<let kLine : bool> : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float fresnel = vfxSchoolFireFresnel(i);
        float grown = min(max(appearance::age() * mat(Speed), 0.0), mat(Maximum));
        float flame = sampleMap(vfx::flameMaskMap, VfxSchoolFireUvs.mask(i)).x * grown;
        float3 hsv = rgbToHsv(sampleMap(albedo, VfxSchoolFireUvs.maps(i)).xyz);
        float alpha = powExp2(mat(AlphaMultipler) * flame, mat(AlphaPower));
        if (kLine)
        {
            float worldZ = mul(scene::inverseView(), float4(i.viewPosition(), 1.0)).z;
            float rise = (mat(EnvWorldPositionLineHeight) - mat(EnvWorldPositionLineLowHeight)) * grown + mat(EnvWorldPositionLineLowHeight);
            float below = rise - mat(EnvWorldPositionLineLowWidth);
            float above = mat(EnvWorldPositionLineLowWidth) + rise;
            float t = saturate((worldZ - above) / (below - above));
            // The game's smoothstep takes the alpha between its square and its slope.
            alpha = ((t * t) * alpha) * (3.0 - t * 2.0);  // formula
        }
        float value = saturate(hsv.z + mat(HSVValue));
        float saturation = saturate(mat(HSVSaturation) + hsv.y);
        float hue = frac(mat(HSVHueShift) + hsv.x);
        float glow = mat(EmissiveMultiplier) * flame;
        glow = matOn(Fresnel) ? glow * fresnel : glow;
        alpha = matOn(Fresnel) ? alpha * fresnel : alpha;
        float3 color = (mat(ColorTint).xyz * value) * hsvToRgb(float3(hue, saturation, 1.0));
        // The game's compile multiplies blue's emission in another order.
        float scale = scene::emissionScale();
        float3 lit = float3((glow * color.x) * scale, (glow * color.y) * scale, (scale * glow) * color.z);
        return float4(lit + color, alpha);
    }
};
