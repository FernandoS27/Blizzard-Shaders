// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gsoft_glass`: glass laid over the G-buffer as much as its albedo's alpha says. The
// roughness map is its opacity, cut below InternalOpacityMult; where neither the opacity nor
// the rim covers it the glass darkens to near black and glints facing away from the sun.
// `scene_def_gsoft_glass_simple` is the opaque simple glass covering by EnvAlpha, wholly where
// metal.

#include "prelude.slangh"
__include "graphs/env/scene/glass_simple";

namespace diablo4::soft
{
/// The albedo the clear glass darkens to [inferred].
static const float kClearGlassAlbedo = 0.003303;
/// The sun's glint: its strength scaled into 0..1, the material's multiplier by a tenth, and
/// the power of how far the normal faces away.
static const float kGlintSunScale = 0.01;
static const float kGlintStrength = 0.1;
static const float kGlintPower = 10.0;

/// The glass's sets: metal and albedo, the normal and the dye's mask, the roughness.
struct SoftGlassUvs
{
    float2 metal, albedo, normal, dyeMask, roughness;

    __init(Interpolants i)
    {
        split(i.texcoord7(), metal, albedo);
        split(i.texcoord8(), normal, dyeMask);
        roughness = i.texcoord9().xy;
    }

    /// @p own where StandardTextureUVType is not 0, else the albedo's UV.
    float2 pick(float2 own) { return mat(StandardTextureUVType) == UvSet.First ? albedo : own; }
};
} // namespace diablo4::soft

public struct EnvSoftGlass : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        soft::SoftGlassUvs uv = soft::SoftGlassUvs(i);
        float3 n = unpackNormal(sampleMap(normal, uv.pick(uv.normal)).xy);
        float4 base = sampleMap(albedo, uv.albedo);
        float3 viewNormal = tangentToView(n, i);

        float nDotV = dot(normalize(normalize(-i.viewPosition())), normalize(viewNormal));
        float doubleSided = matOff(FresnelDoubleSided) ? 0.0 : 1.0;
        float rim = saturate(powExp2((1.0 - nDotV) - (abs(nDotV) - nDotV) * doubleSided, mat(FresnelPower)) *
                             mat(FresnelSlope));

        float opacityMap = sampleMap(roughness, uv.pick(uv.roughness)).x;
        float cut = (opacityMap < mat(InternalOpacityMult) ? 0.0 : 1.0) * opacityMap;
        float opacity = saturate(cut);
        float clear = (1.0 - opacity) * (1.0 - rim);

        float glint = saturate(((mat(EnvEmissiveMultiplier) * soft::kGlintStrength) *
                                saturate(scene::sunStrength() * soft::kGlintSunScale)) *
                               powExp2(1.0 - dot(scene::sunDirection(), viewNormal), soft::kGlintPower));
        float glow = glint * (clear < 0.5 ? 0.0 : 1.0);

        float3 color = env::dyedAlbedo(base.rgb, uv.dyeMask, i);
        float metalMap = sampleMap(metal, uv.pick(uv.metal)).x;

        Surface s;
        s.albedo = (color * glow + color) + (soft::kClearGlassAlbedo - color) * clear;
        s.roughness = cut;
        s.metal = metalMap - metalMap * opacity;
        s.ao = 1.0;
        s.normal = n;
        s.emission = glow;
        s.coverage = ditherVisible(i, ditherThreshold(i.position().xy));
        s.alpha = base.a;
        return s;
    }
};

/// EnvGlassSimple's surface (no light through) over the G-buffer by EnvAlpha towards 1 by the
/// metal map.
public struct EnvSoftGlassSimple : IViewGraph
{
    public static Surface evaluate(Interpolants i)
    {
        Surface s = EnvGlassSimple.evaluate(i);
        env::OwnUvs uv = GlassLayout.uvs(i);
        float metalMap = sampleMap(metal, uv.pick(uv.metal)).x;
        s.alpha = (1.0 - mat(EnvAlpha)) * metalMap + mat(EnvAlpha);
        return s;
    }
};
