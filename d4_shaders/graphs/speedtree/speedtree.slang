// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// SpeedTree's foliage (`speed_tree_8_alpha_pbr`, `speed_tree_8_opaque_pbr`,
// `speed_tree_9_opaque_pbr`): the albedo world-dyed, coloured by a pigment
// map projected from above and a gradient up the tree's height (TEXCOORD1.w),
// cut by a clutter fade against the blue noise.

#include "prelude.slangh"

namespace diablo4::speedtree
{
/// The alpha programs; with @p blended, a flat colour (EnvBlendColor) where the
/// mapped normal faces EnvDir, masked by the dye mask, which also scales the roughness.
Surface alpha(Interpolants i, bool blended)
{
    AlphaUvs uv = AlphaUvs(i);
    float4 pigment = pigmentAt(uv.pigment);
    float3 mapped = tangentToView(unpackNormal(sampleMap(normal, uv.maps).xy), i);
    float2 rough = sampleMap(roughness, uv.maps).xy;

    float4 base = sampleMap(albedo, uv.maps);
    float3 color = foliageDye(base.rgb, i, uv.dyeMask);
    float roughnessValue = rough.x;
    if (blended)
    {
        float blend = mat(EnvBlendOpacity) * sampleMap(worldDyeMask, uv.dyeMask).x * envDirBlend(viewToWorld(mapped));
        color = lerp(color, mat(EnvBlendColor).xyz, blend);
        roughnessValue = envDirRoughness(rough.x, blend);
    }
    float weight = pigmentWeight(uv.height);
    color = lerp(color, pigment.rgb, weight);
    color = foliageGradient(uv.height) * lerp(color, float3(weight, weight, weight), mat(DebugPigment));

    return foliage(foliageHelltide(color), roughnessValue, foliageAo(rough), foliageNormal(mapped), 0.0,
                   clutterCoverageAt(i, pigment, uv.clutter), base.a,
                   sampleMap(translucencyMap, uv.maps).rgb * mat(TranslucencyScale), true);
}

/// `speed_tree_9_alpha_pbr`'s alpha (the albedo's, tested): raised from
/// AlphaScalar towards 1.3 from 30 to 40 units before the eye, then thinned by
/// up to 45% by a global.
Surface speedTree9Alpha(Interpolants i, bool blended)
{
    Surface t = alpha(i, blended);
    float alpha = foliageFarAlpha(i, t.surface.alpha);
    t.surface.alpha = thinnedFoliage(alpha);
    return t;
}

/// The opaque programs: the translucency map tinted and on where EnvUseTranslucency
/// says. The pigment gives way to the albedo up a ramp of the height.
Surface opaque(Interpolants i)
{
    OpaqueUvs uv = OpaqueUvs(i);
    float4 pigment = pigmentAt(uv.pigment);
    float3 mapped = tangentToView(unpackNormal(sampleMap(normal, uv.maps).xy), i);
    float2 rough = sampleMap(roughness, uv.maps).xy;

    float3 color = foliageDye(sampleMap(albedo, uv.maps).rgb, i, uv.dyeMask);
    color = foliageGradient(uv.height) * lerp(pigment.rgb, color, pigmentRamp(uv.height));

    return foliage(foliageHelltide(color), rough.x, foliageAo(rough), foliageNormal(mapped), 0.0,
                   clutterCoverageAt(i, pigment, uv.clutter), 1.0,
                   mat(TranslucencyTint).xyz * sampleMap(translucencyMap, uv.translucency).rgb * mat(TranslucencyScale),
                   matOn(EnvUseTranslucency));
}

/// The opaque programs with no translucency that lay a flat colour
/// (EnvBlendColor) where the mapped normal faces EnvDir, which also scales the
/// roughness; with @p dyed, the world dye under it.
/// Inlined, so an undyed program declares no dye maps (WGSL refuses their alias).
[ForceInline]
Surface opaqueBlend(Interpolants i, bool dyed)
{
    OpaqueUvs uv = OpaqueUvs(i);
    float4 pigment = pigmentAt(uv.pigment);
    float3 mapped = tangentToView(unpackNormal(sampleMap(normal, uv.maps).xy), i);
    float2 rough = sampleMap(roughness, uv.maps).xy;

    float3 color = sampleMap(albedo, uv.maps).rgb;
    if (dyed)
        color = foliageDye(color, i, uv.dyeMask);
    float blend = envDirBlend(viewToWorld(mapped)) * mat(EnvBlendOpacity);
    color = lerp(color, mat(EnvBlendColor).xyz, blend);
    color = foliageGradient(uv.height) * lerp(pigment.rgb, color, pigmentRamp(uv.height));

    return foliage(foliageHelltide(color), envDirRoughness(rough.x, blend), foliageAo(rough), foliageNormal(mapped), 0.0,
                   clutterCoverageAt(i, pigment, uv.clutter), 1.0, 0.0, false);
}

/// The layered programs: a second layer where the tangent-space @p tangent faces
/// LayeredDirectionalVector2, masked by the layer map's alpha, with its own normal and
/// roughness; no translucency. @p rough is the roughness map's, @p occlusion the AO.
Surface layeredOver(Interpolants i, LayeredUvs uv, float3 tangent, float2 rough, float occlusion)
{
    float4 pigment = pigmentAt(uv.pigment);
    float3 color = foliageDye(sampleMap(albedo, uv.maps).rgb, i, uv.dyeMask);
    float blend = env::facingMask(mat(LayeredDirectionalVector2).xyz, viewToWorld(tangentToView(tangent, i)),
                                  mat(LayeredDirectionalBias), mat(LayeredDirectionalPower)) *
                  mat(LayeredDirectionalOpacity) * sampleMap(layerMap, uv.layerMask).a;
    float3 layered = normalize(lerp(tangent, unpackNormal(sampleMap(layerNormalMap, uv.layerNormal).xy), blend));
    color = foliageGradient(uv.height) * lerp(pigment.rgb, color, pigmentRamp(uv.height));

    return foliage(foliageHelltide(color), lerp(rough.x, sampleMap(layerRoughnessMap, uv.layerRoughness).x, blend), occlusion,
                   foliageNormal(tangentToView(layered, i)), 0.0, clutterCoverageAt(i, pigment, uv.clutter), 1.0, 0.0, false);
}
} // namespace diablo4::speedtree

public struct SpeedTreeAlpha : speedtree::IGraph
{
    public static speedtree::Surface evaluate(Interpolants i) { return speedtree::alpha(i, false); }
};

public struct SpeedTreeAlphaBlend : speedtree::IGraph
{
    public static speedtree::Surface evaluate(Interpolants i) { return speedtree::alpha(i, true); }
};

public struct SpeedTree9Alpha : speedtree::IGraph
{
    public static speedtree::Surface evaluate(Interpolants i) { return speedtree::speedTree9Alpha(i, false); }
};

public struct SpeedTree9AlphaBlend : speedtree::IGraph
{
    public static speedtree::Surface evaluate(Interpolants i) { return speedtree::speedTree9Alpha(i, true); }
};

/// `speed_tree_9_alpha_pbr_nearkMask`: SpeedTree9Alpha's alpha, blended where @p kBlended
/// says, kept only past the near mask and where the clutter fade reaches the dither.
public struct SpeedTree9AlphaNearMaskOf<let kBlended : bool> : speedtree::IGraph
{
    public static speedtree::Surface evaluate(Interpolants i)
    {
        speedtree::Surface t = speedtree::speedTree9Alpha(i, kBlended);
        float near = env::nearMask(i, ditherNoise(i.position().xy));
        t.surface.alpha = t.surface.alpha * near *
                          (speedtree::AlphaUvs(i).clutter >= ditherThreshold(i.position().xy) ? 1.0 : 0.0);
        return t;
    }
};
public typealias SpeedTree9AlphaNearMask = SpeedTree9AlphaNearMaskOf<false>;
public typealias SpeedTree9AlphaBlendNearMask = SpeedTree9AlphaNearMaskOf<true>;

public struct SpeedTreeOpaque : speedtree::IGraph
{
    public static speedtree::Surface evaluate(Interpolants i) { return speedtree::opaque(i); }
};

public struct SpeedTreeOpaqueBlend : speedtree::IGraph
{
    public static speedtree::Surface evaluate(Interpolants i) { return speedtree::opaqueBlend(i, false); }
};

public struct SpeedTreeOpaqueBlendDyed : speedtree::IGraph
{
    public static speedtree::Surface evaluate(Interpolants i) { return speedtree::opaqueBlend(i, true); }
};

/// The opaque programs with a second layer over the mapped normal.
public struct SpeedTreeOpaqueLayered : speedtree::IGraph
{
    public static speedtree::Surface evaluate(Interpolants i)
    {
        speedtree::LayeredUvs uv = speedtree::LayeredUvs(i);
        float3 tangent = unpackNormal(sampleMap(normal, uv.maps).xy);
        float2 rough = sampleMap(roughness, uv.maps).xy;
        return speedtree::layeredOver(i, uv, tangent, rough, speedtree::foliageAo(rough));
    }
};

/// `speed_tree_8_alpha_pbr`'s depth pre-pass. The fade is cut on the blue noise; the
/// albedo's alpha, times AlphaScalar, is thinned by the global as SpeedTree 9's is.
public struct SpeedTree8LeafDepth : speedtree::IDepthGraph
{
    public static float alpha(Interpolants i)
    {
        speedtree::LeafDepthUvs uv = speedtree::LeafDepthUvs(i);
        float4 pigment = speedtree::pigmentAt(uv.pigment);
        float a = sampleMap(albedo, uv.maps).a * mat(AlphaScalar);
        portableClip(speedtree::clutterCoverageAt(i, pigment, uv.clutter) > 0.5 ? 1.0 : -1.0);
        return speedtree::thinnedFoliage(a);
    }
};
