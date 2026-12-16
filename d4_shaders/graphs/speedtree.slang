// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// SpeedTree's foliage (`speed_tree_8_alpha_pbr`, `speed_tree_8_opaque_pbr`,
// `speed_tree_9_opaque_pbr`): the albedo world-dyed, coloured by a pigment
// map projected from above and a gradient up the tree's height (TEXCOORD1.w),
// cut by a clutter fade against the blue noise.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

#ifndef D4_S_pigmentSampler
#define D4_S_pigmentSampler s0
#endif
/// The sampler the pigment map (tex144) is read with.
#ifdef D4_VK_BINDINGS
[[vk::binding(D4_VK_S_pigmentSampler, 2)]]
#endif
SamplerState pigmentSampler : register(D4_S_pigmentSampler);

/// The pigment map: its colour and, in alpha, its fade; @p projection is its
/// projection (xy over z).
float4 d4PigmentAt(float4 projection) { return tex144.Sample(pigmentSampler, projection.xy / projection.z); }

/// The projection arrives in TEXCOORD9.
float4 d4Pigment(D4Interpolants i) { return d4PigmentAt(i.texcoord9()); }

/// The clutter fade (@p clutter, times the pigment's alpha where
/// UsePigmentAlphaFade says) kept where it reaches the blue noise, which
/// EnvClutterCutNoiseScale spreads around 0.5.
float d4ClutterCoverageAt(D4Interpolants i, float4 pigment, float clutter)
{
    float noise = d4BlueNoise(i.position().xy);
    float threshold = min(mat(EnvClutterCutNoiseScale), 0.995999992) * 0.5 *
                      (frac(d4FrameCount() * kD4GoldenRatio + noise) * 2.0 - 1.0) + 0.5;
    float fade = mat(UsePigmentAlphaFade) > 0.5 ? pow(pigment.a, mat(EnvPigmentColorAlphaPower)) : 1.0;
    return fade * clutter >= threshold ? 1.0 : 0.0;
}

/// The fade arrives in TEXCOORD10.x.
float d4ClutterCoverage(D4Interpolants i, float4 pigment)
{
    return d4ClutterCoverageAt(i, pigment, i.texcoord10().x);
}

/// The mapped view-space normal bent towards the world's up, then towards the
/// viewer.
float3 d4FoliageNormal(float3 normal)
{
    float4x4 v = d4View();
    normal = lerp(normal, float3(v[0].z, v[1].z, v[2].z), mat(EnvNormalLerpToWorldUp));
    return float3(normal.xy - mat(EnvNormalLerpToView) * normal.xy, lerp(normal.z, 1.0, mat(EnvNormalLerpToView)));
}

/// The world dye, its map placed about a pivot.
float3 d4FoliageDye(float3 base, D4Interpolants i, float2 maskUv)
{
    float3 world = d4WorldPosition(i);
    float2 dyeUv = float2(-((world.x - mat(EnvWorldDyePivotX)) / mat(EnvWorldDyeSize)),
                          (world.y - mat(EnvWorldDyePivotY)) / mat(EnvWorldDyeSize));
    float3 dyed = d4WorldDyeAt(base, dyeUv, d4ViewToWorld(i.viewNormal()), maskUv);
    return mat(EnvWorldDyeActive) > 0.5 ? dyed : base;
}

/// The colour gradient up the tree: base to top by the height, biased and raised.
float3 d4FoliageGradient(float height)
{
    float ratio = pow(clamp(mat(SpeedTreeColorGradHeightBias) + height, 0.00999999978, 1.0),
                      mat(SpeedTreeColorGradRatioPower));
    return lerp(mat(SpeedTreeColorGradBaseColor).xyz, mat(SpeedTreeColorGradTopColor).xyz, ratio);
}

/// The alpha programs' pigment share: a smoothstep down the height between
/// PigmentGradientMin and Max, raised by PigmentScalar, none below a scalar of 0.01.
float d4PigmentWeight(float height)
{
    float t = saturate((1.0 - height - mat(PigmentGradientMin)) / (mat(PigmentGradientMax) - mat(PigmentGradientMin)));
    return saturate(d4SmoothCurve(t) + mat(PigmentScalar)) * (mat(PigmentScalar) < 0.00999999978 ? 0.0 : 1.0);
}

float3 d4FoliageHelltide(float3 color)
{
    return d4HelltideDesaturate(color);
}

/// The alpha programs: maps in TEXCOORD11.xy, the dye mask in TEXCOORD8.xy;
/// with @p blended, a flat colour (EnvBlendColor) where the mapped normal faces
/// EnvDir, which also scales the roughness.
D4SpeedTreeSurface d4SpeedTreeAlpha(D4Interpolants i, bool blended)
{
    float2 uv = i.texcoord11().xy, maskUv = i.texcoord8().xy;
    float4 pigment = d4Pigment(i);
    float height = i.texcoord1().w;
    float3 mapped = d4TangentToView(d4UnpackNormal(d4Sample(normal, uv).xy), i);
    float2 rough = d4Sample(roughness, uv).xy;

    float4 base = d4Sample(albedo, uv);
    float3 color = d4FoliageDye(base.rgb, i, maskUv);
    float roughnessValue = rough.x;
    if (blended)
    {
        float3 dir = float3(mat(EnvDirX), mat(EnvDirY), mat(EnvDirZ));
        float blend = mat(EnvBlendOpacity) * d4Sample(worldDyeMask, maskUv).x *
                      d4FacingMask(dir, d4ViewToWorld(mapped), mat(EnvBlendBias), mat(EnvBlendPower));
        color = lerp(color, mat(EnvBlendColor).xyz, blend);
        roughnessValue = lerp(rough.x, saturate(rough.x * mat(EnvRoughnessMultiplier)), blend);
    }
    float weight = d4PigmentWeight(height);
    color = lerp(color, pigment.rgb, weight);
    color = d4FoliageGradient(height) * lerp(color, float3(weight, weight, weight), mat(DebugPigment));

    D4SpeedTreeSurface t;
    t.surface.albedo = d4FoliageHelltide(color);
    t.surface.roughness = roughnessValue;
    t.surface.metal = 0.0;
    t.surface.ao = lerp(1.0, rough.y, mat(EnvAOInfluence));
    t.surface.normal = d4FoliageNormal(mapped);
    t.surface.emission = 0.0;
    t.surface.coverage = d4ClutterCoverage(i, pigment);
    t.surface.alpha = base.a;
    t.translucency = d4Sample(tex104, uv).rgb * mat(TranslucencyScale);
    t.translucent = true;
    return t;
}

public struct SpeedTreeAlpha : ID4SpeedTreeGraph
{
    public static D4SpeedTreeSurface evaluate(D4Interpolants i) { return d4SpeedTreeAlpha(i, false); }
};

public struct SpeedTreeAlphaBlend : ID4SpeedTreeGraph
{
    public static D4SpeedTreeSurface evaluate(D4Interpolants i) { return d4SpeedTreeAlpha(i, true); }
};

/// The hash of the global that thins `speed_tree_9_alpha_pbr`'s leaves [inferred: a setting].
static const uint kFoliageThinning = 847879739;

/// A leaf's @p alpha raised from AlphaScalar toward 1.3 from 30 to 40 units before
/// the eye.
float d4FoliageFarAlpha(D4Interpolants i, float alpha)
{
    float far = saturate((-30.0 - i.viewPosition().z) * 0.100000001);
    return lerp(mat(AlphaScalar), 1.29999995, d4SmoothCurve(far)) * alpha;
}

/// A leaf's @p alpha thinned by up to 45% by the global.
float d4ThinnedFoliage(float alpha) { return alpha * -0.449999988 * d4NamedGlobal(kFoliageThinning) + alpha; }

/// `speed_tree_9_alpha_pbr`'s alpha (the albedo's, tested): raised from
/// AlphaScalar towards 1.3 from 30 to 40 units before the eye, then thinned by
/// up to 45% by a global.
D4SpeedTreeSurface d4SpeedTree9Alpha(D4Interpolants i, bool blended)
{
    D4SpeedTreeSurface t = d4SpeedTreeAlpha(i, blended);
    float alpha = d4FoliageFarAlpha(i, t.surface.alpha);
    t.surface.alpha = d4ThinnedFoliage(alpha);
    return t;
}

public struct SpeedTree9Alpha : ID4SpeedTreeGraph
{
    public static D4SpeedTreeSurface evaluate(D4Interpolants i) { return d4SpeedTree9Alpha(i, false); }
};

public struct SpeedTree9AlphaBlend : ID4SpeedTreeGraph
{
    public static D4SpeedTreeSurface evaluate(D4Interpolants i) { return d4SpeedTree9Alpha(i, true); }
};

/// The opaque programs: maps in TEXCOORD8.xy, the dye mask in its zw, the
/// translucency map in TEXCOORD11.xy, tinted and on where EnvUseTranslucency
/// says. The pigment gives way to the albedo up a ramp of the height.
public struct SpeedTreeOpaque : ID4SpeedTreeGraph
{
    public static D4SpeedTreeSurface evaluate(D4Interpolants i)
    {
        float4 uv8 = i.texcoord8();
        float4 pigment = d4Pigment(i);
        float height = i.texcoord1().w;
        float3 mapped = d4TangentToView(d4UnpackNormal(d4Sample(normal, uv8.xy).xy), i);
        float2 rough = d4Sample(roughness, uv8.xy).xy;

        float3 color = d4FoliageDye(d4Sample(albedo, uv8.xy).rgb, i, uv8.zw);
        float ramp = lerp(1.0, pow(saturate(mat(SpeedTreeColorGradHeightBias) + height), mat(PigmentRampPower)),
                          mat(PigmentScalar));
        color = d4FoliageGradient(height) * lerp(pigment.rgb, color, ramp);

        D4SpeedTreeSurface t;
        t.surface.albedo = d4FoliageHelltide(color);
        t.surface.roughness = rough.x;
        t.surface.metal = 0.0;
        t.surface.ao = lerp(1.0, rough.y, mat(EnvAOInfluence));
        t.surface.normal = d4FoliageNormal(mapped);
        t.surface.emission = 0.0;
        t.surface.coverage = d4ClutterCoverage(i, pigment);
        t.surface.alpha = 1.0;
        t.translucency = mat(TranslucencyTint).xyz * d4Sample(tex104, i.texcoord11().xy).rgb * mat(TranslucencyScale);
        t.translucent = mat(EnvUseTranslucency) > 0.5;
        return t;
    }
};

/// The opaque programs with no translucency that lay a flat colour
/// (EnvBlendColor) where the mapped normal faces EnvDir, which also scales the
/// roughness; with @p dyed, the world dye under it (its mask in TEXCOORD8.zw).
/// Inlined, so an undyed program declares no dye maps (WGSL refuses their alias).
[ForceInline]
D4SpeedTreeSurface d4SpeedTreeOpaqueBlend(D4Interpolants i, bool dyed)
{
    float4 uv8 = i.texcoord8();
    float4 pigment = d4Pigment(i);
    float height = i.texcoord1().w;
    float3 mapped = d4TangentToView(d4UnpackNormal(d4Sample(normal, uv8.xy).xy), i);
    float2 rough = d4Sample(roughness, uv8.xy).xy;

    float3 color = d4Sample(albedo, uv8.xy).rgb;
    if (dyed)
        color = d4FoliageDye(color, i, uv8.zw);
    float3 dir = float3(mat(EnvDirX), mat(EnvDirY), mat(EnvDirZ));
    float blend = d4FacingMask(dir, d4ViewToWorld(mapped), mat(EnvBlendBias), mat(EnvBlendPower)) * mat(EnvBlendOpacity);
    color = lerp(color, mat(EnvBlendColor).xyz, blend);
    float ramp = lerp(1.0, pow(saturate(mat(SpeedTreeColorGradHeightBias) + height), mat(PigmentRampPower)),
                      mat(PigmentScalar));
    color = d4FoliageGradient(height) * lerp(pigment.rgb, color, ramp);

    D4SpeedTreeSurface t;
    t.surface.albedo = d4FoliageHelltide(color);
    t.surface.roughness = lerp(rough.x, saturate(rough.x * mat(EnvRoughnessMultiplier)), blend);
    t.surface.metal = 0.0;
    t.surface.ao = lerp(1.0, rough.y, mat(EnvAOInfluence));
    t.surface.normal = d4FoliageNormal(mapped);
    t.surface.emission = 0.0;
    t.surface.coverage = d4ClutterCoverage(i, pigment);
    t.surface.alpha = 1.0;
    t.translucency = 0.0;
    t.translucent = false;
    return t;
}

public struct SpeedTreeOpaqueBlend : ID4SpeedTreeGraph
{
    public static D4SpeedTreeSurface evaluate(D4Interpolants i) { return d4SpeedTreeOpaqueBlend(i, false); }
};

public struct SpeedTreeOpaqueBlendDyed : ID4SpeedTreeGraph
{
    public static D4SpeedTreeSurface evaluate(D4Interpolants i) { return d4SpeedTreeOpaqueBlend(i, true); }
};

/// The opaque programs with a second layer where the mapped normal faces
/// LayeredDirectionalVector2, masked by tex11's alpha (TEXCOORD9.zw): its
/// normal (tex47) and roughness (tex112) in TEXCOORD8. The maps sit in
/// TEXCOORD9.xy, the dye mask in TEXCOORD10.xy, the pigment's projection in
/// TEXCOORD11 and the clutter fade in TEXCOORD12.x; no translucency.
public struct SpeedTreeOpaqueLayered : ID4SpeedTreeGraph
{
    public static D4SpeedTreeSurface evaluate(D4Interpolants i)
    {
        float4 uv8 = i.texcoord8(), uv9 = i.texcoord9();
        float4 pigment = d4PigmentAt(i.texcoord11());
        float height = i.texcoord1().w;
        float3 tangent = d4UnpackNormal(d4Sample(normal, uv9.xy).xy);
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
        t.surface.ao = lerp(1.0, rough.y, mat(EnvAOInfluence));
        t.surface.normal = d4FoliageNormal(d4TangentToView(layered, i));
        t.surface.emission = 0.0;
        t.surface.coverage = d4ClutterCoverageAt(i, pigment, i.texcoord12().x);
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
public struct SpeedTree8LeafDepth : ID4SpeedTreeDepthGraph
{
    public static float alpha(D4Interpolants i)
    {
        float4 pigment = d4PigmentAt(i.texcoord8());
        float a = d4Sample(albedo, i.texcoord10().xy).a * mat(AlphaScalar);
        d4Clip(d4ClutterCoverageAt(i, pigment, i.texcoord9().x) > 0.5 ? 1.0 : -1.0);
        return d4ThinnedFoliage(a);
    }
};
