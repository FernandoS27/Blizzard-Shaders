// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The last SpeedTree programs (P32), each the nearest built graph with what
// its permutation adds or drops.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// `scene_def_gbuff_tree_8_alpha_pbr`'s permutation 0: SpeedTree8AlphaStatic
/// with no EnvDir blend.
public struct SpeedTree8AlphaStaticUnblended : ID4SpeedTreeGraph
{
    public static D4SpeedTreeSurface evaluate(D4Interpolants i)
    {
        float2 uv = i.texcoord8().xy, maskUv = i.texcoord9().xy;
        float height = (i.texcoord7().z - d4BoundsMin().z) / (d4BoundsMax().z - d4BoundsMin().z);
        float3 mapped = d4TangentToView(d4UnpackNormal(d4Sample(normal, uv).xy), i);
        float2 rough = d4Sample(roughness, uv).xy;

        float4 base = d4Sample(albedo, uv);
        float3 color = d4FoliageDye(base.rgb, i, maskUv);

        float t = saturate((saturate(mat(SpeedTreeColorGradHeightBias) + height) - mat(PigmentGradientMin)) /
                           (mat(PigmentGradientMax) - mat(PigmentGradientMin)));
        float weight = saturate(t * t * (3.0 - t * 2.0) + mat(PigmentScalar)) * (mat(PigmentScalar) < 0.00999999978 ? 0.0 : 1.0);
        color = lerp(color, mat(StaticPigmentColor).xyz, weight);
        float3 gradient = lerp(mat(SpeedTreeColorGradBaseColor).xyz, mat(SpeedTreeColorGradTopColor).xyz,
                               pow(height, mat(SpeedTreeColorGradRatioPower)));

        float close = saturate((-30.0 - i.viewPosition().z) * 0.100000001);
        float alpha = lerp(mat(AlphaScalar), 1.29999995, close * close * (3.0 - close * 2.0)) * base.a;

        D4SpeedTreeSurface s;
        s.surface.albedo = d4FoliageHelltide(gradient * lerp(color, float3(weight, weight, weight), mat(DebugPigment)));
        s.surface.roughness = rough.x;
        s.surface.metal = 0.0;
        s.surface.ao = lerp(1.0, rough.y, mat(EnvAOInfluence));
        s.surface.normal = d4FoliageNormal(mapped);
        s.surface.emission = 0.0;
        s.surface.coverage = d4ClutterCoverageAt(i, mat(StaticPigmentColor), i.color0().x);
        s.surface.alpha = alpha * -0.449999988 * d4NamedGlobal(kFoliageThinning) + alpha;
        s.translucency = d4Sample(tex104, uv).rgb * mat(TranslucencyScale);
        s.translucent = true;
        return s;
    }
};

/// The static-pigment trees' height: up the appearance's bounds (TEXCOORD7.z).
float d4TreeBoundsHeight(D4Interpolants i) { return (i.texcoord7().z - d4BoundsMin().z) / (d4BoundsMax().z - d4BoundsMin().z); }

/// Their colour gradient: base to top by the height raised, unbiased.
float3 d4TreeStaticGradient(float height)
{
    return lerp(mat(SpeedTreeColorGradBaseColor).xyz, mat(SpeedTreeColorGradTopColor).xyz,
                pow(height, mat(SpeedTreeColorGradRatioPower)));
}

/// The flat pigment giving way to @p color up a ramp of @p height, under the gradient.
float3 d4TreeStaticPigment(float3 color, float height)
{
    float ramp = lerp(1.0, pow(saturate(mat(SpeedTreeColorGradHeightBias) + height), mat(PigmentRampPower)),
                      mat(PigmentScalar));
    return d4TreeStaticGradient(height) * lerp(mat(StaticPigmentColor).xyz, color, ramp);
}

/// `scene_def_gbuff_tree_8_opaque_pbr`'s permutation 0: SpeedTreeOpaque with
/// the flat pigment and no world dye; maps in TEXCOORD9.xy, the translucency
/// map in TEXCOORD8.xy, the clutter fade in COLOR0.x.
public struct SpeedTreeOpaqueStatic : ID4SpeedTreeGraph
{
    public static D4SpeedTreeSurface evaluate(D4Interpolants i)
    {
        float2 uv = i.texcoord9().xy;
        float height = d4TreeBoundsHeight(i);
        float3 mapped = d4TangentToView(d4UnpackNormal(d4Sample(normal, uv).xy), i);
        float2 rough = d4Sample(roughness, uv).xy;

        D4SpeedTreeSurface t;
        t.surface.albedo = d4FoliageHelltide(d4TreeStaticPigment(d4Sample(albedo, uv).rgb, height));
        t.surface.roughness = rough.x;
        t.surface.metal = 0.0;
        t.surface.ao = lerp(1.0, rough.y, mat(EnvAOInfluence));
        t.surface.normal = d4FoliageNormal(mapped);
        t.surface.emission = 0.0;
        t.surface.coverage = d4ClutterCoverageAt(i, mat(StaticPigmentColor), i.color0().x);
        t.surface.alpha = 1.0;
        t.translucency = mat(TranslucencyTint).xyz * d4Sample(tex104, i.texcoord8().xy).rgb * mat(TranslucencyScale);
        t.translucent = mat(EnvUseTranslucency) > 0.5;
        return t;
    }
};

/// Its permutation 2: the EnvDir blend (SpeedTreeOpaqueBlend's, undyed) under
/// the flat pigment; maps in TEXCOORD8.xy.
public struct SpeedTreeOpaqueStaticBlend : ID4SpeedTreeGraph
{
    public static D4SpeedTreeSurface evaluate(D4Interpolants i)
    {
        float2 uv = i.texcoord8().xy;
        float height = d4TreeBoundsHeight(i);
        float3 mapped = d4TangentToView(d4UnpackNormal(d4Sample(normal, uv).xy), i);
        float2 rough = d4Sample(roughness, uv).xy;

        float3 dir = float3(mat(EnvDirX), mat(EnvDirY), mat(EnvDirZ));
        float blend = d4FacingMask(dir, d4ViewToWorld(mapped), mat(EnvBlendBias), mat(EnvBlendPower)) * mat(EnvBlendOpacity);
        float3 color = lerp(d4Sample(albedo, uv).rgb, mat(EnvBlendColor).xyz, blend);

        D4SpeedTreeSurface t;
        t.surface.albedo = d4FoliageHelltide(d4TreeStaticPigment(color, height));
        t.surface.roughness = lerp(rough.x, saturate(rough.x * mat(EnvRoughnessMultiplier)), blend);
        t.surface.metal = 0.0;
        t.surface.ao = lerp(1.0, rough.y, mat(EnvAOInfluence));
        t.surface.normal = d4FoliageNormal(mapped);
        t.surface.emission = 0.0;
        t.surface.coverage = d4ClutterCoverageAt(i, mat(StaticPigmentColor), i.color0().x);
        t.surface.alpha = 1.0;
        t.translucency = 0.0;
        t.translucent = false;
        return t;
    }
};

/// `speed_tree_9_opaque_pbr_nearMask`: SpeedTreeOpaque, its clutter cut times
/// the near mask and the dither (TEXCOORD10.x) both cut and tested.
public struct SpeedTreeOpaqueNearMask : ID4SpeedTreeGraph
{
    public static D4SpeedTreeSurface evaluate(D4Interpolants i)
    {
        D4SpeedTreeSurface t = SpeedTreeOpaque.evaluate(i);
        float near = d4NearMask(i, d4DitherNoise(i.position().xy));
        float kept = (i.texcoord10().x >= d4DitherThreshold(i.position().xy) ? 1.0 : 0.0) * near * t.surface.coverage;
        t.surface.coverage = kept;
        t.surface.alpha = kept;
        return t;
    }
};

/// `speed_tree_9_alpha_pbr_nearkMask`'s blending permutation: SpeedTree9AlphaNearMask's, blended.
public struct SpeedTree9AlphaBlendNearMask : ID4SpeedTreeGraph
{
    public static D4SpeedTreeSurface evaluate(D4Interpolants i)
    {
        D4SpeedTreeSurface t = d4SpeedTree9Alpha(i, true);
        float near = d4NearMask(i, d4DitherNoise(i.position().xy));
        t.surface.alpha = t.surface.alpha * near *
                          (i.texcoord10().x >= d4DitherThreshold(i.position().xy) ? 1.0 : 0.0);
        return t;
    }
};

/// `speed_tree_8_alpha_pbr_Standard_DoubleSided_EmissiveTranslucency`: the
/// blended alpha tree (d4SpeedTreeAlpha's) with speed_tree_9's alpha and no
/// translucency map; it glows where its normal turns from the sun.
public struct SpeedTree8AlphaEmissiveTranslucency : ID4SpeedTreeGraph
{
    public static D4SpeedTreeSurface evaluate(D4Interpolants i)
    {
        float2 uv = i.texcoord11().xy, maskUv = i.texcoord8().xy;
        float4 pigment = d4Pigment(i);
        float height = i.texcoord1().w;
        float3 mapped = d4TangentToView(d4UnpackNormal(d4Sample(normal, uv).xy), i);
        float2 rough = d4Sample(roughness, uv).xy;

        float4 base = d4Sample(albedo, uv);
        float3 dir = float3(mat(EnvDirX), mat(EnvDirY), mat(EnvDirZ));
        float blend = mat(EnvBlendOpacity) * d4Sample(worldDyeMask, maskUv).x *
                      d4FacingMask(dir, d4ViewToWorld(mapped), mat(EnvBlendBias), mat(EnvBlendPower));
        float3 color = lerp(d4FoliageDye(base.rgb, i, maskUv), mat(EnvBlendColor).xyz, blend);
        float weight = d4PigmentWeight(height);
        color = lerp(color, pigment.rgb, weight);
        color = d4FoliageGradient(height) * lerp(color, float3(weight, weight, weight), mat(DebugPigment));

        float close = saturate((-30.0 - i.viewPosition().z) * 0.100000001);
        float alpha = lerp(mat(AlphaScalar), 1.29999995, close * close * (3.0 - close * 2.0)) * base.a;
        float3 n = d4FoliageNormal(mapped);
        float away = 1.0 - max(dot(n, d4SunDirection()), 0.0);

        D4SpeedTreeSurface t;
        t.surface.albedo = d4FoliageHelltide(color);
        t.surface.roughness = lerp(rough.x, saturate(rough.x * mat(EnvRoughnessMultiplier)), blend);
        t.surface.metal = 0.0;
        t.surface.ao = lerp(1.0, rough.y, mat(EnvAOInfluence));
        t.surface.normal = n;
        t.surface.emission = pow(away, mat(TranslucencyEmissiveScatter)) * mat(TranslucencyEmissiveIntensity) * d4SunStrength();
        t.surface.coverage = d4ClutterCoverage(i, pigment);
        t.surface.alpha = alpha * -0.449999988 * d4NamedGlobal(kFoliageThinning) + alpha;
        t.translucency = 0.0;
        t.translucent = false;
        return t;
    }
};
