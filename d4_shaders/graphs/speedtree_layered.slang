// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// SpeedTree 8's opaque programs with a second layer beyond SpeedTreeOpaqueLayered's
// (graphs/speedtree.slang): the same sets (maps in TEXCOORD9.xy, the layer in its zw
// and in TEXCOORD8, the dye mask in TEXCOORD10.xy, the pigment's projection in
// TEXCOORD11, the clutter fade in TEXCOORD12.x).

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// SpeedTreeOpaqueLayered's surface over the tangent-space @p tangent, its occlusion @p ao.
D4SpeedTreeSurface d4SpeedTreeLayeredOver(D4Interpolants i, float3 tangent, float ao)
{
    float4 uv8 = i.texcoord8(), uv9 = i.texcoord9();
    float4 pigment = d4PigmentAt(i.texcoord11());
    float height = i.texcoord1().w;
    float2 rough = d4Sample(roughness, uv9.xy).xy;

    float3 color = d4FoliageDye(d4Sample(albedo, uv9.xy).rgb, i, i.texcoord10().xy);
    float blend = d4FacingMask(mat(LayeredDirectionalVector2).xyz, d4ViewToWorld(d4TangentToView(tangent, i)),
                               mat(LayeredDirectionalBias), mat(LayeredDirectionalPower)) *
                  mat(LayeredDirectionalOpacity) * d4Sample(tex11, uv9.zw).a;
    float ramp = lerp(1.0, pow(saturate(mat(SpeedTreeColorGradHeightBias) + height), mat(PigmentRampPower)),
                      mat(PigmentScalar));
    float3 layered = normalize(lerp(tangent, d4UnpackNormal(d4Sample(tex47, uv8.xy).xy), blend));
    color = d4FoliageGradient(height) * lerp(pigment.rgb, color, ramp);

    D4SpeedTreeSurface t;
    t.surface.albedo = d4FoliageHelltide(color);
    t.surface.roughness = lerp(rough.x, d4Sample(tex112, uv8.zw).x, blend);
    t.surface.metal = 0.0;
    t.surface.ao = ao;
    t.surface.normal = d4FoliageNormal(d4TangentToView(layered, i));
    t.surface.emission = 0.0;
    t.surface.coverage = d4ClutterCoverageAt(i, pigment, i.texcoord12().x);
    t.surface.alpha = 1.0;
    t.translucency = 0.0;
    t.translucent = false;
    return t;
}

/// `speed_tree_8_opaque_pbr_layered`: a detail normal (tex48 at TEXCOORD13.xy)
/// under the mapped one, which overwrites it by EnvNormalBlendOverwriteStrength;
/// the occlusion is its own map's (tex81, the same set).
public struct SpeedTreeOpaqueDetailLayered : ID4SpeedTreeGraph
{
    public static D4SpeedTreeSurface evaluate(D4Interpolants i)
    {
        float2 detailUv = i.texcoord13().xy;
        float3 b = d4UnpackNormal(d4Sample(normal, i.texcoord9().xy).xy);
        float3 d = d4UnpackNormal(d4Sample(tex48, detailUv).xy);
        float strength = mat(EnvNormalBlendOverwriteStrength);
        float3 tangent = normalize(float3((d.xy + b.xy) - strength * d.xy, strength * (b.z - d.z) + d.z));
        return d4SpeedTreeLayeredOver(i, tangent, d4Sample(ao, detailUv).x);
    }
};

/// `speed_tree_8_opaque_pbr`'s layered permutation that blends: the layer brings
/// its colour (tex11's rgb) too, and a flat colour (EnvBlendColor) is laid where
/// the mapped normal faces EnvDir, which also scales the roughness. The normal
/// is not bent.
public struct SpeedTreeOpaqueLayeredBlend : ID4SpeedTreeGraph
{
    public static D4SpeedTreeSurface evaluate(D4Interpolants i)
    {
        float4 uv8 = i.texcoord8(), uv9 = i.texcoord9();
        float4 pigment = d4PigmentAt(i.texcoord11());
        float height = i.texcoord1().w;
        float3 tangent = d4UnpackNormal(d4Sample(normal, uv9.xy).xy);
        float3 mapped = d4ViewToWorld(d4TangentToView(tangent, i));
        float2 rough = d4Sample(roughness, uv9.xy).xy;
        float4 layer = d4Sample(tex11, uv9.zw);

        float3 color = d4FoliageDye(d4Sample(albedo, uv9.xy).rgb, i, i.texcoord10().xy);
        float blend = d4FacingMask(mat(LayeredDirectionalVector2).xyz, mapped, mat(LayeredDirectionalBias),
                                   mat(LayeredDirectionalPower)) *
                      mat(LayeredDirectionalOpacity) * layer.a;
        color = lerp(color, layer.rgb, blend);
        float envBlend = d4FacingMask(float3(mat(EnvDirX), mat(EnvDirY), mat(EnvDirZ)), mapped, mat(EnvBlendBias),
                                      mat(EnvBlendPower)) *
                         mat(EnvBlendOpacity);
        color = lerp(color, mat(EnvBlendColor).xyz, envBlend);
        float ramp = lerp(1.0, pow(saturate(mat(SpeedTreeColorGradHeightBias) + height), mat(PigmentRampPower)),
                          mat(PigmentScalar));
        float3 layered = normalize(lerp(tangent, d4UnpackNormal(d4Sample(tex47, uv8.xy).xy), blend));
        color = d4FoliageGradient(height) * lerp(pigment.rgb, color, ramp);
        float blendedRough = lerp(rough.x, saturate(rough.x * mat(EnvRoughnessMultiplier)), envBlend);

        D4SpeedTreeSurface t;
        t.surface.albedo = d4FoliageHelltide(color);
        t.surface.roughness = lerp(blendedRough, d4Sample(tex112, uv8.zw).x, blend);
        t.surface.metal = 0.0;
        t.surface.ao = lerp(1.0, rough.y, mat(EnvAOInfluence));
        t.surface.normal = d4TangentToView(layered, i);
        t.surface.emission = 0.0;
        t.surface.coverage = d4ClutterCoverageAt(i, pigment, i.texcoord12().x);
        t.surface.alpha = 1.0;
        t.translucency = 0.0;
        t.translucent = false;
        return t;
    }
};

/// `speed_tree_9_alpha_pbr_nearkMask`: SpeedTree9Alpha's alpha, kept only past
/// the near mask and where the clutter fade (TEXCOORD10.x) reaches the dither.
public struct SpeedTree9AlphaNearMask : ID4SpeedTreeGraph
{
    public static D4SpeedTreeSurface evaluate(D4Interpolants i)
    {
        D4SpeedTreeSurface t = d4SpeedTree9Alpha(i, false);
        float near = d4NearMask(i, d4DitherNoise(i.position().xy));
        t.surface.alpha = t.surface.alpha * near *
                          (i.texcoord10().x >= d4DitherThreshold(i.position().xy) ? 1.0 : 0.0);
        return t;
    }
};
