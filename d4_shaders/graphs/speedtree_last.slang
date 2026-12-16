// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The last SpeedTree programs (P32), each the nearest built graph with what
// its permutation adds or drops.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

/// `scene_def_gbuff_tree_8_alpha_pbr`'s permutation 0: SpeedTree8AlphaStatic
/// with no EnvDir blend.
public struct SpeedTree8AlphaStaticUnblended : speedtree::IGraph
{
    public static speedtree::Surface evaluate(Interpolants i)
    {
        float2 uv = i.texcoord8().xy, maskUv = i.texcoord9().xy;
        float height = (i.texcoord7().z - actor::boundsMin().z) / (actor::boundsMax().z - actor::boundsMin().z);
        float3 mapped = tangentToView(unpackNormal(sampleMap(normal, uv).xy), i);
        float2 rough = sampleMap(roughness, uv).xy;

        float4 base = sampleMap(albedo, uv);
        float3 color = speedtree::foliageDye(base.rgb, i, maskUv);

        float t = saturate((saturate(mat(SpeedTreeColorGradHeightBias) + height) - mat(PigmentGradientMin)) /
                           (mat(PigmentGradientMax) - mat(PigmentGradientMin)));
        float weight = saturate(smoothCurve(t) + mat(PigmentScalar)) * (mat(PigmentScalar) < 0.00999999978 ? 0.0 : 1.0);
        color = lerp(color, mat(StaticPigmentColor).xyz, weight);
        float3 gradient = lerp(mat(SpeedTreeColorGradBaseColor).xyz, mat(SpeedTreeColorGradTopColor).xyz,
                               pow(height, mat(SpeedTreeColorGradRatioPower)));

        float alpha = speedtree::foliageFarAlpha(i, base.a);

        speedtree::Surface s;
        s.surface.albedo = speedtree::foliageHelltide(gradient * lerp(color, float3(weight, weight, weight), mat(DebugPigment)));
        s.surface.roughness = rough.x;
        s.surface.metal = 0.0;
        s.surface.ao = lerp(1.0, rough.y, mat(EnvAOInfluence));
        s.surface.normal = speedtree::foliageNormal(mapped);
        s.surface.emission = 0.0;
        s.surface.coverage = speedtree::clutterCoverageAt(i, mat(StaticPigmentColor), i.color0().x);
        s.surface.alpha = speedtree::thinnedFoliage(alpha);
        s.translucency = sampleMap(tex104, uv).rgb * mat(TranslucencyScale);
        s.translucent = true;
        return s;
    }
};

namespace diablo4::speedtree
{
/// The static-pigment trees' height: up the appearance's bounds (TEXCOORD7.z).
float boundsHeight(Interpolants i) { return (i.texcoord7().z - actor::boundsMin().z) / (actor::boundsMax().z - actor::boundsMin().z); }

/// Their colour gradient: base to top by the height raised, unbiased.
float3 staticGradient(float height)
{
    return lerp(mat(SpeedTreeColorGradBaseColor).xyz, mat(SpeedTreeColorGradTopColor).xyz,
                pow(height, mat(SpeedTreeColorGradRatioPower)));
}

/// The flat pigment giving way to @p color up a ramp of @p height, under the gradient.
float3 staticPigment(float3 color, float height)
{
    float ramp = lerp(1.0, pow(saturate(mat(SpeedTreeColorGradHeightBias) + height), mat(PigmentRampPower)),
                      mat(PigmentScalar));
    return staticGradient(height) * lerp(mat(StaticPigmentColor).xyz, color, ramp);
}
} // namespace diablo4::speedtree

/// `scene_def_gbuff_tree_8_opaque_pbr`'s permutation 0: SpeedTreeOpaque with
/// the flat pigment and no world dye; maps in TEXCOORD9.xy, the translucency
/// map in TEXCOORD8.xy, the clutter fade in COLOR0.x.
public struct SpeedTreeOpaqueStatic : speedtree::IGraph
{
    public static speedtree::Surface evaluate(Interpolants i)
    {
        float2 uv = i.texcoord9().xy;
        float height = speedtree::boundsHeight(i);
        float3 mapped = tangentToView(unpackNormal(sampleMap(normal, uv).xy), i);
        float2 rough = sampleMap(roughness, uv).xy;

        speedtree::Surface t;
        t.surface.albedo = speedtree::foliageHelltide(speedtree::staticPigment(sampleMap(albedo, uv).rgb, height));
        t.surface.roughness = rough.x;
        t.surface.metal = 0.0;
        t.surface.ao = lerp(1.0, rough.y, mat(EnvAOInfluence));
        t.surface.normal = speedtree::foliageNormal(mapped);
        t.surface.emission = 0.0;
        t.surface.coverage = speedtree::clutterCoverageAt(i, mat(StaticPigmentColor), i.color0().x);
        t.surface.alpha = 1.0;
        t.translucency = mat(TranslucencyTint).xyz * sampleMap(tex104, i.texcoord8().xy).rgb * mat(TranslucencyScale);
        t.translucent = mat(EnvUseTranslucency) > 0.5;
        return t;
    }
};

/// Its permutation 2: the EnvDir blend (SpeedTreeOpaqueBlend's, undyed) under
/// the flat pigment; maps in TEXCOORD8.xy.
public struct SpeedTreeOpaqueStaticBlend : speedtree::IGraph
{
    public static speedtree::Surface evaluate(Interpolants i)
    {
        float2 uv = i.texcoord8().xy;
        float height = speedtree::boundsHeight(i);
        float3 mapped = tangentToView(unpackNormal(sampleMap(normal, uv).xy), i);
        float2 rough = sampleMap(roughness, uv).xy;

        float3 dir = float3(mat(EnvDirX), mat(EnvDirY), mat(EnvDirZ));
        float blend = env::facingMask(dir, viewToWorld(mapped), mat(EnvBlendBias), mat(EnvBlendPower)) * mat(EnvBlendOpacity);
        float3 color = lerp(sampleMap(albedo, uv).rgb, mat(EnvBlendColor).xyz, blend);

        speedtree::Surface t;
        t.surface.albedo = speedtree::foliageHelltide(speedtree::staticPigment(color, height));
        t.surface.roughness = lerp(rough.x, saturate(rough.x * mat(EnvRoughnessMultiplier)), blend);
        t.surface.metal = 0.0;
        t.surface.ao = lerp(1.0, rough.y, mat(EnvAOInfluence));
        t.surface.normal = speedtree::foliageNormal(mapped);
        t.surface.emission = 0.0;
        t.surface.coverage = speedtree::clutterCoverageAt(i, mat(StaticPigmentColor), i.color0().x);
        t.surface.alpha = 1.0;
        t.translucency = 0.0;
        t.translucent = false;
        return t;
    }
};

/// `speed_tree_9_opaque_pbr_nearMask`: SpeedTreeOpaque, its clutter cut times
/// the near mask and the dither (TEXCOORD10.x) both cut and tested.
public struct SpeedTreeOpaqueNearMask : speedtree::IGraph
{
    public static speedtree::Surface evaluate(Interpolants i)
    {
        speedtree::Surface t = SpeedTreeOpaque.evaluate(i);
        float near = env::nearMask(i, ditherNoise(i.position().xy));
        float kept = (i.texcoord10().x >= ditherThreshold(i.position().xy) ? 1.0 : 0.0) * near * t.surface.coverage;
        t.surface.coverage = kept;
        t.surface.alpha = kept;
        return t;
    }
};

/// `speed_tree_9_alpha_pbr_nearkMask`'s blending permutation: SpeedTree9AlphaNearMask's, blended.
public struct SpeedTree9AlphaBlendNearMask : speedtree::IGraph
{
    public static speedtree::Surface evaluate(Interpolants i)
    {
        speedtree::Surface t = speedtree::speedTree9Alpha(i, true);
        float near = env::nearMask(i, ditherNoise(i.position().xy));
        t.surface.alpha = t.surface.alpha * near *
                          (i.texcoord10().x >= ditherThreshold(i.position().xy) ? 1.0 : 0.0);
        return t;
    }
};

/// `speed_tree_8_alpha_pbr_Standard_DoubleSided_EmissiveTranslucency`: the
/// blended alpha tree (speedtree::alpha's) with speed_tree_9's alpha and no
/// translucency map; it glows where its normal turns from the sun.
public struct SpeedTree8AlphaEmissiveTranslucency : speedtree::IGraph
{
    public static speedtree::Surface evaluate(Interpolants i)
    {
        float2 uv = i.texcoord11().xy, maskUv = i.texcoord8().xy;
        float4 pigment = speedtree::pigment(i);
        float height = i.texcoord1().w;
        float3 mapped = tangentToView(unpackNormal(sampleMap(normal, uv).xy), i);
        float2 rough = sampleMap(roughness, uv).xy;

        float4 base = sampleMap(albedo, uv);
        float3 dir = float3(mat(EnvDirX), mat(EnvDirY), mat(EnvDirZ));
        float blend = mat(EnvBlendOpacity) * sampleMap(worldDyeMask, maskUv).x *
                      env::facingMask(dir, viewToWorld(mapped), mat(EnvBlendBias), mat(EnvBlendPower));
        float3 color = lerp(speedtree::foliageDye(base.rgb, i, maskUv), mat(EnvBlendColor).xyz, blend);
        float weight = speedtree::pigmentWeight(height);
        color = lerp(color, pigment.rgb, weight);
        color = speedtree::foliageGradient(height) * lerp(color, float3(weight, weight, weight), mat(DebugPigment));

        float alpha = speedtree::foliageFarAlpha(i, base.a);
        float3 n = speedtree::foliageNormal(mapped);
        float away = 1.0 - max(dot(n, scene::sunDirection()), 0.0);

        speedtree::Surface t;
        t.surface.albedo = speedtree::foliageHelltide(color);
        t.surface.roughness = lerp(rough.x, saturate(rough.x * mat(EnvRoughnessMultiplier)), blend);
        t.surface.metal = 0.0;
        t.surface.ao = lerp(1.0, rough.y, mat(EnvAOInfluence));
        t.surface.normal = n;
        t.surface.emission = pow(away, mat(TranslucencyEmissiveScatter)) * mat(TranslucencyEmissiveIntensity) * scene::sunStrength();
        t.surface.coverage = speedtree::clutterCoverage(i, pigment);
        t.surface.alpha = speedtree::thinnedFoliage(alpha);
        t.translucency = 0.0;
        t.translucent = false;
        return t;
    }
};
