// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// What SpeedTree's foliage graphs share: where their maps arrive, the pigment and
// its clutter fade, the colour gradient up the tree, the bent normal, the world dye
// and the far leaves' alpha.

#include "prelude.slangh"

namespace diablo4::speedtree
{
/// The clutter cut's noise scale is held under this.
static const float kClutterNoiseMax = 0.996;
/// The gradient's ratio is kept above this before its power.
static const float kGradientFloor = 0.01;
/// Below this PigmentScalar a tree takes no pigment.
static const float kMinPigmentScalar = 0.01;
/// A leaf's alpha rises from AlphaScalar toward 1.3 from 30 to 40 units before the
/// eye (the view's z).
static const float kFarAlphaZ = -30.0;
static const float kFarAlphaInvSpan = 0.1;
static const float kFarAlpha = 1.3;
/// The global thins a leaf by up to 45%.
static const float kThinning = -0.45;
/// The hash of the global that thins `speed_tree_9_alpha_pbr`'s leaves [inferred: a setting].
static const uint kFoliageThinning = 847879739;

/// The height of an object-space @p z up the appearance's bounds.
float boundsHeight(float z) { return (z - actor::boundsMin().z) / (actor::boundsMax().z - actor::boundsMin().z); }

// ---- Where the maps arrive. The vertex half writes the material's transforms two to
// an interpolant from TEXCOORD8, then the pigment's projection, the clutter fade and
// the raw UV (graphs/vertex/speedtree/uvs.slang); the height up the tree is TEXCOORD1.w.

/// The alpha programs: maps in TEXCOORD11.xy, the dye mask in TEXCOORD8.xy, the
/// pigment's projection in TEXCOORD9, the clutter fade in TEXCOORD10.x.
public struct AlphaUvs
{
    public float2 maps, dyeMask;
    public float4 pigment;
    public float clutter, height;

    public __init(Interpolants i)
    {
        maps = i.texcoord11().xy;
        dyeMask = i.texcoord8().xy;
        pigment = i.texcoord9();
        clutter = i.texcoord10().x;
        height = i.texcoord1().w;
    }
};

/// The opaque programs: maps in TEXCOORD8.xy, the dye mask in its zw, the pigment's
/// projection in TEXCOORD9, the clutter fade in TEXCOORD10.x, the translucency map
/// in TEXCOORD11.xy.
public struct OpaqueUvs
{
    public float2 maps, dyeMask, translucency;
    public float4 pigment;
    public float clutter, height;

    public __init(Interpolants i)
    {
        maps = i.texcoord8().xy;
        dyeMask = i.texcoord8().zw;
        pigment = i.texcoord9();
        clutter = i.texcoord10().x;
        translucency = i.texcoord11().xy;
        height = i.texcoord1().w;
    }
};

/// The layered programs: maps in TEXCOORD9.xy and the layer's mask in its zw, the
/// layer's normal and roughness in TEXCOORD8, the dye mask in TEXCOORD10.xy, the
/// pigment's projection in TEXCOORD11, the clutter fade in TEXCOORD12.x and a detail
/// set in TEXCOORD13.xy.
public struct LayeredUvs
{
    public float2 maps, layerMask, layerNormal, layerRoughness, dyeMask, detail;
    public float4 pigment;
    public float clutter, height;

    public __init(Interpolants i)
    {
        maps = i.texcoord9().xy;
        layerMask = i.texcoord9().zw;
        layerNormal = i.texcoord8().xy;
        layerRoughness = i.texcoord8().zw;
        dyeMask = i.texcoord10().xy;
        pigment = i.texcoord11();
        clutter = i.texcoord12().x;
        detail = i.texcoord13().xy;
        height = i.texcoord1().w;
    }
};

/// The emissive programs: maps in TEXCOORD12.xy, the dye mask in TEXCOORD8.zw, the
/// glow's colour map in TEXCOORD8.xy and its mask in TEXCOORD9.xy, the pigment's
/// projection in TEXCOORD10, the clutter fade in TEXCOORD11.x.
public struct EmissiveUvs
{
    public float2 maps, dyeMask, glowColor, glowMask;
    public float4 pigment;
    public float clutter, height;

    public __init(Interpolants i)
    {
        maps = i.texcoord12().xy;
        dyeMask = i.texcoord8().zw;
        glowColor = i.texcoord8().xy;
        glowMask = i.texcoord9().xy;
        pigment = i.texcoord10();
        clutter = i.texcoord11().x;
        height = i.texcoord1().w;
    }
};

/// The static-pigment programs (`scene_def_gbuff_tree_8_*_pbr`): maps in TEXCOORD8.xy
/// and the dye mask in TEXCOORD9.xy, the height up the appearance's bounds from
/// TEXCOORD7.z, the clutter fade in COLOR0.x.
public struct StaticUvs
{
    public float2 maps, dyeMask;
    public float clutter, height;

    public __init(Interpolants i)
    {
        maps = i.texcoord8().xy;
        dyeMask = i.texcoord9().xy;
        clutter = i.color0().x;
        height = boundsHeight(i.texcoord7().z);
    }
};

/// The static-pigment opaque programs with translucency: maps in TEXCOORD9.xy, the
/// translucency map in TEXCOORD8.xy, the rest as StaticUvs.
public struct StaticOpaqueUvs
{
    public float2 maps, translucency;
    public float clutter, height;

    public __init(Interpolants i)
    {
        maps = i.texcoord9().xy;
        translucency = i.texcoord8().xy;
        clutter = i.color0().x;
        height = boundsHeight(i.texcoord7().z);
    }
};

/// `speed_tree_8_alpha_pbr`'s depth pre-pass: the pigment's projection in TEXCOORD8,
/// the clutter fade in TEXCOORD9.x and the raw UV in TEXCOORD10.xy.
public struct LeafDepthUvs
{
    public float4 pigment;
    public float clutter;
    public float2 maps;

    public __init(Interpolants i)
    {
        pigment = i.texcoord8();
        clutter = i.texcoord9().x;
        maps = i.texcoord10().xy;
    }
};

// ---- The stages

/// The pigment map: its colour and, in alpha, its fade; @p projection is its
/// projection (xy over z).
float4 pigmentAt(float4 projection) { return pigmentMap.Sample(pigmentSampler, projection.xy / projection.z); }

/// The clutter fade (@p clutter, times the pigment's alpha where
/// UsePigmentAlphaFade says) kept where it reaches the blue noise, which
/// EnvClutterCutNoiseScale spreads around 0.5.
float clutterCoverageAt(Interpolants i, float4 pigment, float clutter)
{
    float noise = blueNoiseAt(i.position().xy);
    float threshold = min(mat(EnvClutterCutNoiseScale), kClutterNoiseMax) * 0.5 *
                      toSigned(frac(scene::frameCount() * kGoldenRatio + noise)) + 0.5;
    float fade = matOn(UsePigmentAlphaFade) ? pow(pigment.a, mat(EnvPigmentColorAlphaPower)) : 1.0;
    return fade * clutter >= threshold ? 1.0 : 0.0;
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
    return matOn(EnvWorldDyeActive) ? dyed : base;
}

/// The colour gradient up the tree: base to top by the height, biased and raised.
float3 foliageGradient(float height)
{
    float ratio = pow(clamp(mat(SpeedTreeColorGradHeightBias) + height, kGradientFloor, 1.0),
                      mat(SpeedTreeColorGradRatioPower));
    return lerp(mat(SpeedTreeColorGradBaseColor).xyz, mat(SpeedTreeColorGradTopColor).xyz, ratio);
}

/// The alpha programs' pigment share: a smoothstep down the height between
/// PigmentGradientMin and Max, raised by PigmentScalar, none below a scalar of 0.01.
float pigmentWeight(float height)
{
    float t = saturate((1.0 - height - mat(PigmentGradientMin)) / (mat(PigmentGradientMax) - mat(PigmentGradientMin)));
    return saturate(smoothCurve(t) + mat(PigmentScalar)) * (mat(PigmentScalar) < kMinPigmentScalar ? 0.0 : 1.0);
}

/// The opaque programs' ramp from the pigment to the albedo up the height.
float pigmentRamp(float height)
{
    return lerp(1.0, pow(saturate(mat(SpeedTreeColorGradHeightBias) + height), mat(PigmentRampPower)), mat(PigmentScalar));
}

float3 foliageHelltide(float3 color)
{
    return helltideDesaturate(color);
}

/// A flat colour (EnvBlendColor) where the mapped normal (@p world, in world space)
/// faces EnvDir, how much of it.
float envDirBlend(float3 world)
{
    float3 dir = float3(mat(EnvDirX), mat(EnvDirY), mat(EnvDirZ));
    return env::facingMask(dir, world, mat(EnvBlendBias), mat(EnvBlendPower));
}

/// The roughness the EnvDir blend scales.
float envDirRoughness(float rough, float blend)
{
    return lerp(rough, saturate(rough * mat(EnvRoughnessMultiplier)), blend);
}

/// A leaf's @p alpha raised from AlphaScalar toward 1.3 from 30 to 40 units before
/// the eye.
float foliageFarAlpha(Interpolants i, float alpha)
{
    float far = saturate((kFarAlphaZ - i.viewPosition().z) * kFarAlphaInvSpan);
    return lerp(mat(AlphaScalar), kFarAlpha, smoothCurve(far)) * alpha;
}

/// A leaf's @p alpha thinned by up to 45% by the global.
float thinnedFoliage(float alpha) { return alpha * kThinning * scene::namedGlobal(kFoliageThinning) + alpha; }

/// The static-pigment trees' colour gradient: base to top by the height raised, unbiased.
float3 staticGradient(float height)
{
    return lerp(mat(SpeedTreeColorGradBaseColor).xyz, mat(SpeedTreeColorGradTopColor).xyz,
                pow(height, mat(SpeedTreeColorGradRatioPower)));
}

/// The flat pigment giving way to @p color up a ramp of @p height, under the gradient.
float3 staticPigment(float3 color, float height)
{
    return staticGradient(height) * lerp(mat(StaticPigmentColor).xyz, color, pigmentRamp(height));
}

/// A leaf: no metal, and no glow but @p emission.
Surface foliage(float3 color, float rough, float occlusion, float3 n, float emission, float coverage, float opacity,
                float3 translucency, bool translucent)
{
    Surface t;
    t.surface.albedo = color;
    t.surface.roughness = rough;
    t.surface.metal = 0.0;
    t.surface.ao = occlusion;
    t.surface.normal = n;
    t.surface.emission = emission;
    t.surface.coverage = coverage;
    t.surface.alpha = opacity;
    t.translucency = translucency;
    t.translucent = translucent;
    return t;
}

/// The occlusion a tree's roughness map carries in y, by EnvAOInfluence.
float foliageAo(float2 rough) { return lerp(1.0, rough.y, mat(EnvAOInfluence)); }
} // namespace diablo4::speedtree
