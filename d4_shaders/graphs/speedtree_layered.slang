// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// SpeedTree 8's opaque programs with a second layer beyond SpeedTreeOpaqueLayered's
// (graphs/speedtree.slang): the same sets (maps in TEXCOORD9.xy, the layer in its zw
// and in TEXCOORD8, the dye mask in TEXCOORD10.xy, the pigment's projection in
// TEXCOORD11, the clutter fade in TEXCOORD12.x).

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

namespace diablo4::speedtree
{
/// SpeedTreeOpaqueLayered's surface over the tangent-space @p tangent, its occlusion @p ao.
Surface layeredOver(Interpolants i, float3 tangent, float ao)
{
    float4 uv8 = i.texcoord8(), uv9 = i.texcoord9();
    float4 pigment = pigmentAt(i.texcoord11());
    float height = i.texcoord1().w;
    float2 rough = sampleMap(roughness, uv9.xy).xy;

    float3 color = foliageDye(sampleMap(albedo, uv9.xy).rgb, i, i.texcoord10().xy);
    float blend = env::facingMask(mat(LayeredDirectionalVector2).xyz, viewToWorld(tangentToView(tangent, i)),
                               mat(LayeredDirectionalBias), mat(LayeredDirectionalPower)) *
                  mat(LayeredDirectionalOpacity) * sampleMap(tex11, uv9.zw).a;
    float ramp = lerp(1.0, pow(saturate(mat(SpeedTreeColorGradHeightBias) + height), mat(PigmentRampPower)),
                      mat(PigmentScalar));
    float3 layered = normalize(lerp(tangent, unpackNormal(sampleMap(tex47, uv8.xy).xy), blend));
    color = foliageGradient(height) * lerp(pigment.rgb, color, ramp);

    Surface t;
    t.surface.albedo = foliageHelltide(color);
    t.surface.roughness = lerp(rough.x, sampleMap(tex112, uv8.zw).x, blend);
    t.surface.metal = 0.0;
    t.surface.ao = ao;
    t.surface.normal = foliageNormal(tangentToView(layered, i));
    t.surface.emission = 0.0;
    t.surface.coverage = clutterCoverageAt(i, pigment, i.texcoord12().x);
    t.surface.alpha = 1.0;
    t.translucency = 0.0;
    t.translucent = false;
    return t;
}
} // namespace diablo4::speedtree

/// `speed_tree_8_opaque_pbr_layered`: a detail normal (tex48 at TEXCOORD13.xy)
/// under the mapped one, which overwrites it by EnvNormalBlendOverwriteStrength;
/// the occlusion is its own map's (tex81, the same set).
public struct SpeedTreeOpaqueDetailLayered : speedtree::IGraph
{
    public static speedtree::Surface evaluate(Interpolants i)
    {
        float2 detailUv = i.texcoord13().xy;
        float3 b = unpackNormal(sampleMap(normal, i.texcoord9().xy).xy);
        float3 d = unpackNormal(sampleMap(tex48, detailUv).xy);
        float strength = mat(EnvNormalBlendOverwriteStrength);
        float3 tangent = normalize(float3((d.xy + b.xy) - strength * d.xy, strength * (b.z - d.z) + d.z));
        return speedtree::layeredOver(i, tangent, sampleMap(ao, detailUv).x);
    }
};

/// `speed_tree_8_opaque_pbr`'s layered permutation that blends: the layer brings
/// its colour (tex11's rgb) too, and a flat colour (EnvBlendColor) is laid where
/// the mapped normal faces EnvDir, which also scales the roughness. The normal
/// is not bent.
public struct SpeedTreeOpaqueLayeredBlend : speedtree::IGraph
{
    public static speedtree::Surface evaluate(Interpolants i)
    {
        float4 uv8 = i.texcoord8(), uv9 = i.texcoord9();
        float4 pigment = speedtree::pigmentAt(i.texcoord11());
        float height = i.texcoord1().w;
        float3 tangent = unpackNormal(sampleMap(normal, uv9.xy).xy);
        float3 mapped = viewToWorld(tangentToView(tangent, i));
        float2 rough = sampleMap(roughness, uv9.xy).xy;
        float4 layer = sampleMap(tex11, uv9.zw);

        float3 color = speedtree::foliageDye(sampleMap(albedo, uv9.xy).rgb, i, i.texcoord10().xy);
        float blend = env::facingMask(mat(LayeredDirectionalVector2).xyz, mapped, mat(LayeredDirectionalBias),
                                   mat(LayeredDirectionalPower)) *
                      mat(LayeredDirectionalOpacity) * layer.a;
        color = lerp(color, layer.rgb, blend);
        float envBlend = env::facingMask(float3(mat(EnvDirX), mat(EnvDirY), mat(EnvDirZ)), mapped, mat(EnvBlendBias),
                                      mat(EnvBlendPower)) *
                         mat(EnvBlendOpacity);
        color = lerp(color, mat(EnvBlendColor).xyz, envBlend);
        float ramp = lerp(1.0, pow(saturate(mat(SpeedTreeColorGradHeightBias) + height), mat(PigmentRampPower)),
                          mat(PigmentScalar));
        float3 layered = normalize(lerp(tangent, unpackNormal(sampleMap(tex47, uv8.xy).xy), blend));
        color = speedtree::foliageGradient(height) * lerp(pigment.rgb, color, ramp);
        float blendedRough = lerp(rough.x, saturate(rough.x * mat(EnvRoughnessMultiplier)), envBlend);

        speedtree::Surface t;
        t.surface.albedo = speedtree::foliageHelltide(color);
        t.surface.roughness = lerp(blendedRough, sampleMap(tex112, uv8.zw).x, blend);
        t.surface.metal = 0.0;
        t.surface.ao = lerp(1.0, rough.y, mat(EnvAOInfluence));
        t.surface.normal = tangentToView(layered, i);
        t.surface.emission = 0.0;
        t.surface.coverage = speedtree::clutterCoverageAt(i, pigment, i.texcoord12().x);
        t.surface.alpha = 1.0;
        t.translucency = 0.0;
        t.translucent = false;
        return t;
    }
};

/// `speed_tree_9_alpha_pbr_nearkMask`: SpeedTree9Alpha's alpha, kept only past
/// the near mask and where the clutter fade (TEXCOORD10.x) reaches the dither.
public struct SpeedTree9AlphaNearMask : speedtree::IGraph
{
    public static speedtree::Surface evaluate(Interpolants i)
    {
        speedtree::Surface t = speedtree::speedTree9Alpha(i, false);
        float near = env::nearMask(i, ditherNoise(i.position().xy));
        t.surface.alpha = t.surface.alpha * near *
                          (i.texcoord10().x >= ditherThreshold(i.position().xy) ? 1.0 : 0.0);
        return t;
    }
};
