// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// SpeedTree's foliage (`speed_tree_8_alpha_pbr`, `speed_tree_8_opaque_pbr`,
// `speed_tree_9_opaque_pbr`): the albedo world-dyed, coloured by a pigment
// map projected from above and a gradient up the tree's height (TEXCOORD1.w),
// cut by a clutter fade against the blue noise.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

#ifndef D4_S_pigmentSampler
#define D4_S_pigmentSampler s0
#endif
/// The sampler the pigment map (tex144) is read with.
#ifdef D4_VK_BINDINGS
[[vk::binding(D4_VK_S_pigmentSampler, 2)]]
#endif
SamplerState pigmentSampler : register(D4_S_pigmentSampler);

namespace diablo4::speedtree
{
/// The pigment map: its colour and, in alpha, its fade; @p projection is its
/// projection (xy over z).
float4 pigmentAt(float4 projection) { return tex144.Sample(pigmentSampler, projection.xy / projection.z); }

/// The projection arrives in TEXCOORD9.
float4 pigment(Interpolants i) { return pigmentAt(i.texcoord9()); }

/// The clutter fade (@p clutter, times the pigment's alpha where
/// UsePigmentAlphaFade says) kept where it reaches the blue noise, which
/// EnvClutterCutNoiseScale spreads around 0.5.
float clutterCoverageAt(Interpolants i, float4 pigment, float clutter)
{
    float noise = blueNoiseAt(i.position().xy);
    float threshold = min(mat(EnvClutterCutNoiseScale), 0.995999992) * 0.5 *
                      (frac(scene::frameCount() * kGoldenRatio + noise) * 2.0 - 1.0) + 0.5;
    float fade = mat(UsePigmentAlphaFade) > 0.5 ? pow(pigment.a, mat(EnvPigmentColorAlphaPower)) : 1.0;
    return fade * clutter >= threshold ? 1.0 : 0.0;
}

/// The fade arrives in TEXCOORD10.x.
float clutterCoverage(Interpolants i, float4 pigment)
{
    return clutterCoverageAt(i, pigment, i.texcoord10().x);
}

/// The mapped view-space normal bent towards the world's up, then towards the
/// viewer.
float3 foliageNormal(float3 normal)
{
    float4x4 v = scene::view();
    normal = lerp(normal, float3(v[0].z, v[1].z, v[2].z), mat(EnvNormalLerpToWorldUp));
    return float3(normal.xy - mat(EnvNormalLerpToView) * normal.xy, lerp(normal.z, 1.0, mat(EnvNormalLerpToView)));
}

/// The world dye, its map placed about a pivot.
float3 foliageDye(float3 base, Interpolants i, float2 maskUv)
{
    float3 world = worldPosition(i);
    float2 dyeUv = float2(-((world.x - mat(EnvWorldDyePivotX)) / mat(EnvWorldDyeSize)),
                          (world.y - mat(EnvWorldDyePivotY)) / mat(EnvWorldDyeSize));
    float3 dyed = env::worldDyeAt(base, dyeUv, viewToWorld(i.viewNormal()), maskUv);
    return mat(EnvWorldDyeActive) > 0.5 ? dyed : base;
}

/// The colour gradient up the tree: base to top by the height, biased and raised.
float3 foliageGradient(float height)
{
    float ratio = pow(clamp(mat(SpeedTreeColorGradHeightBias) + height, 0.00999999978, 1.0),
                      mat(SpeedTreeColorGradRatioPower));
    return lerp(mat(SpeedTreeColorGradBaseColor).xyz, mat(SpeedTreeColorGradTopColor).xyz, ratio);
}

/// The alpha programs' pigment share: a smoothstep down the height between
/// PigmentGradientMin and Max, raised by PigmentScalar, none below a scalar of 0.01.
float pigmentWeight(float height)
{
    float t = saturate((1.0 - height - mat(PigmentGradientMin)) / (mat(PigmentGradientMax) - mat(PigmentGradientMin)));
    return saturate(smoothCurve(t) + mat(PigmentScalar)) * (mat(PigmentScalar) < 0.00999999978 ? 0.0 : 1.0);
}

float3 foliageHelltide(float3 color)
{
    return helltideDesaturate(color);
}

/// The alpha programs: maps in TEXCOORD11.xy, the dye mask in TEXCOORD8.xy;
/// with @p blended, a flat colour (EnvBlendColor) where the mapped normal faces
/// EnvDir, which also scales the roughness.
Surface alpha(Interpolants i, bool blended)
{
    float2 uv = i.texcoord11().xy, maskUv = i.texcoord8().xy;
    float4 pigment = pigment(i);
    float height = i.texcoord1().w;
    float3 mapped = tangentToView(unpackNormal(sampleMap(normal, uv).xy), i);
    float2 rough = sampleMap(roughness, uv).xy;

    float4 base = sampleMap(albedo, uv);
    float3 color = foliageDye(base.rgb, i, maskUv);
    float roughnessValue = rough.x;
    if (blended)
    {
        float3 dir = float3(mat(EnvDirX), mat(EnvDirY), mat(EnvDirZ));
        float blend = mat(EnvBlendOpacity) * sampleMap(worldDyeMask, maskUv).x *
                      env::facingMask(dir, viewToWorld(mapped), mat(EnvBlendBias), mat(EnvBlendPower));
        color = lerp(color, mat(EnvBlendColor).xyz, blend);
        roughnessValue = lerp(rough.x, saturate(rough.x * mat(EnvRoughnessMultiplier)), blend);
    }
    float weight = pigmentWeight(height);
    color = lerp(color, pigment.rgb, weight);
    color = foliageGradient(height) * lerp(color, float3(weight, weight, weight), mat(DebugPigment));

    Surface t;
    t.surface.albedo = foliageHelltide(color);
    t.surface.roughness = roughnessValue;
    t.surface.metal = 0.0;
    t.surface.ao = lerp(1.0, rough.y, mat(EnvAOInfluence));
    t.surface.normal = foliageNormal(mapped);
    t.surface.emission = 0.0;
    t.surface.coverage = clutterCoverage(i, pigment);
    t.surface.alpha = base.a;
    t.translucency = sampleMap(tex104, uv).rgb * mat(TranslucencyScale);
    t.translucent = true;
    return t;
}

/// A leaf's @p alpha raised from AlphaScalar toward 1.3 from 30 to 40 units before
/// the eye.
float foliageFarAlpha(Interpolants i, float alpha)
{
    float far = saturate((-30.0 - i.viewPosition().z) * 0.100000001);
    return lerp(mat(AlphaScalar), 1.29999995, smoothCurve(far)) * alpha;
}

/// A leaf's @p alpha thinned by up to 45% by the global.
float thinnedFoliage(float alpha) { return alpha * -0.449999988 * scene::namedGlobal(kFoliageThinning) + alpha; }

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

/// The opaque programs with no translucency that lay a flat colour
/// (EnvBlendColor) where the mapped normal faces EnvDir, which also scales the
/// roughness; with @p dyed, the world dye under it (its mask in TEXCOORD8.zw).
/// Inlined, so an undyed program declares no dye maps (WGSL refuses their alias).
[ForceInline]
Surface opaqueBlend(Interpolants i, bool dyed)
{
    float4 uv8 = i.texcoord8();
    float4 pigment = pigment(i);
    float height = i.texcoord1().w;
    float3 mapped = tangentToView(unpackNormal(sampleMap(normal, uv8.xy).xy), i);
    float2 rough = sampleMap(roughness, uv8.xy).xy;

    float3 color = sampleMap(albedo, uv8.xy).rgb;
    if (dyed)
        color = foliageDye(color, i, uv8.zw);
    float3 dir = float3(mat(EnvDirX), mat(EnvDirY), mat(EnvDirZ));
    float blend = env::facingMask(dir, viewToWorld(mapped), mat(EnvBlendBias), mat(EnvBlendPower)) * mat(EnvBlendOpacity);
    color = lerp(color, mat(EnvBlendColor).xyz, blend);
    float ramp = lerp(1.0, pow(saturate(mat(SpeedTreeColorGradHeightBias) + height), mat(PigmentRampPower)),
                      mat(PigmentScalar));
    color = foliageGradient(height) * lerp(pigment.rgb, color, ramp);

    Surface t;
    t.surface.albedo = foliageHelltide(color);
    t.surface.roughness = lerp(rough.x, saturate(rough.x * mat(EnvRoughnessMultiplier)), blend);
    t.surface.metal = 0.0;
    t.surface.ao = lerp(1.0, rough.y, mat(EnvAOInfluence));
    t.surface.normal = foliageNormal(mapped);
    t.surface.emission = 0.0;
    t.surface.coverage = clutterCoverage(i, pigment);
    t.surface.alpha = 1.0;
    t.translucency = 0.0;
    t.translucent = false;
    return t;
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

/// The hash of the global that thins `speed_tree_9_alpha_pbr`'s leaves [inferred: a setting].
static const uint kFoliageThinning = 847879739;

public struct SpeedTree9Alpha : speedtree::IGraph
{
    public static speedtree::Surface evaluate(Interpolants i) { return speedtree::speedTree9Alpha(i, false); }
};

public struct SpeedTree9AlphaBlend : speedtree::IGraph
{
    public static speedtree::Surface evaluate(Interpolants i) { return speedtree::speedTree9Alpha(i, true); }
};

/// The opaque programs: maps in TEXCOORD8.xy, the dye mask in its zw, the
/// translucency map in TEXCOORD11.xy, tinted and on where EnvUseTranslucency
/// says. The pigment gives way to the albedo up a ramp of the height.
public struct SpeedTreeOpaque : speedtree::IGraph
{
    public static speedtree::Surface evaluate(Interpolants i)
    {
        float4 uv8 = i.texcoord8();
        float4 pigment = speedtree::pigment(i);
        float height = i.texcoord1().w;
        float3 mapped = tangentToView(unpackNormal(sampleMap(normal, uv8.xy).xy), i);
        float2 rough = sampleMap(roughness, uv8.xy).xy;

        float3 color = speedtree::foliageDye(sampleMap(albedo, uv8.xy).rgb, i, uv8.zw);
        float ramp = lerp(1.0, pow(saturate(mat(SpeedTreeColorGradHeightBias) + height), mat(PigmentRampPower)),
                          mat(PigmentScalar));
        color = speedtree::foliageGradient(height) * lerp(pigment.rgb, color, ramp);

        speedtree::Surface t;
        t.surface.albedo = speedtree::foliageHelltide(color);
        t.surface.roughness = rough.x;
        t.surface.metal = 0.0;
        t.surface.ao = lerp(1.0, rough.y, mat(EnvAOInfluence));
        t.surface.normal = speedtree::foliageNormal(mapped);
        t.surface.emission = 0.0;
        t.surface.coverage = speedtree::clutterCoverage(i, pigment);
        t.surface.alpha = 1.0;
        t.translucency = mat(TranslucencyTint).xyz * sampleMap(tex104, i.texcoord11().xy).rgb * mat(TranslucencyScale);
        t.translucent = mat(EnvUseTranslucency) > 0.5;
        return t;
    }
};

public struct SpeedTreeOpaqueBlend : speedtree::IGraph
{
    public static speedtree::Surface evaluate(Interpolants i) { return speedtree::opaqueBlend(i, false); }
};

public struct SpeedTreeOpaqueBlendDyed : speedtree::IGraph
{
    public static speedtree::Surface evaluate(Interpolants i) { return speedtree::opaqueBlend(i, true); }
};

/// The opaque programs with a second layer where the mapped normal faces
/// LayeredDirectionalVector2, masked by tex11's alpha (TEXCOORD9.zw): its
/// normal (tex47) and roughness (tex112) in TEXCOORD8. The maps sit in
/// TEXCOORD9.xy, the dye mask in TEXCOORD10.xy, the pigment's projection in
/// TEXCOORD11 and the clutter fade in TEXCOORD12.x; no translucency.
public struct SpeedTreeOpaqueLayered : speedtree::IGraph
{
    public static speedtree::Surface evaluate(Interpolants i)
    {
        float4 uv8 = i.texcoord8(), uv9 = i.texcoord9();
        float4 pigment = speedtree::pigmentAt(i.texcoord11());
        float height = i.texcoord1().w;
        float3 tangent = unpackNormal(sampleMap(normal, uv9.xy).xy);
        float2 rough = sampleMap(roughness, uv9.xy).xy;

        float3 color = speedtree::foliageDye(sampleMap(albedo, uv9.xy).rgb, i, i.texcoord10().xy);
        float blend = env::facingMask(mat(LayeredDirectionalVector2).xyz, viewToWorld(tangentToView(tangent, i)),
                                   mat(LayeredDirectionalBias), mat(LayeredDirectionalPower)) *
                      mat(LayeredDirectionalOpacity) * sampleMap(tex11, uv9.zw).a;
        float ramp = lerp(1.0, pow(saturate(mat(SpeedTreeColorGradHeightBias) + height), mat(PigmentRampPower)),
                          mat(PigmentScalar));
        float3 layered = normalize(lerp(tangent, unpackNormal(sampleMap(tex47, uv8.xy).xy), blend));
        color = speedtree::foliageGradient(height) * lerp(pigment.rgb, color, ramp);

        speedtree::Surface t;
        t.surface.albedo = speedtree::foliageHelltide(color);
        t.surface.roughness = lerp(rough.x, sampleMap(tex112, uv8.zw).x, blend);
        t.surface.metal = 0.0;
        t.surface.ao = lerp(1.0, rough.y, mat(EnvAOInfluence));
        t.surface.normal = speedtree::foliageNormal(tangentToView(layered, i));
        t.surface.emission = 0.0;
        t.surface.coverage = speedtree::clutterCoverageAt(i, pigment, i.texcoord12().x);
        t.surface.alpha = 1.0;
        t.translucency = 0.0;
        t.translucent = false;
        return t;
    }
};

/// `speed_tree_8_alpha_pbr`'s depth pre-pass: the pigment's projection in
/// TEXCOORD8, the clutter fade in TEXCOORD9.x and the raw UV in TEXCOORD10.xy.
/// The fade is cut on the blue noise; the albedo's alpha, times AlphaScalar, is
/// thinned by the global as SpeedTree 9's is.
public struct SpeedTree8LeafDepth : speedtree::IDepthGraph
{
    public static float alpha(Interpolants i)
    {
        float4 pigment = speedtree::pigmentAt(i.texcoord8());
        float a = sampleMap(albedo, i.texcoord10().xy).a * mat(AlphaScalar);
        portableClip(speedtree::clutterCoverageAt(i, pigment, i.texcoord9().x) > 0.5 ? 1.0 : -1.0);
        return speedtree::thinnedFoliage(a);
    }
};
