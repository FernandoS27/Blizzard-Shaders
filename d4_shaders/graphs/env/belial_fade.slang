// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// BelialFade (`*_BelialFade`): a shader's graph with a ring swept across the
// world. The ring grows from a fixed centre as a global progress runs 0..1, its
// edge broken by a noise map; behind it the surface is cut, on it the surface
// takes the ring's colour and glows. The node is laid over its base graph's
// finished surface; the base graphs here are the plain shaders' with their UV
// sets moved up one, the noise's set taking the first.

#include "prelude.slangh"
__include "graphs/env/banner/banner";
__include "graphs/env/layered/variants";
__include "graphs/speedtree/speedtree";

namespace diablo4::belial
{

/// The ring's centre in the world [inferred: Belial's arena].
static const float3 kArenaCentre = float3(-8.8, -8.28, 0.33);
/// How fast the moving noise drifts, per second.
static const float kNoiseDrift = 0.1;
/// The sweep is idle below this progress, fading in over 1 / kIdleSlope.
static const float kIdleEnd = asfloat(0x3CA3D700u);
static const float kIdleSlope = asfloat(0x4248000Du);
/// Past this progress (negated) the dither cuts everything, over 1 / -kDoneSlope.
static const float kDoneOffset = -0.95;
static const float kDoneSlope = asfloat(0xC19FFFFEu);
/// Past this progress the pieces collapse to their origins.
static const float kCollapseAt = 0.95;

/// Where the ring is for a pixel.
public struct Ring
{
    /// 0 on the ring, 1 a ring's width or more from it.
    public float edge;
    /// 1 outside the ring (still drawn), 0 behind it.
    public float outside;
    /// 1 before the sweep starts, when the node leaves the surface alone.
    public float idle;
    /// 1 until the sweep ends, then the dither cuts everything.
    public float notDone;
    /// The ring's emission, before idle fades it.
    public float glow;
    public float3 color;
};

/// From this pixel to the ring's centre [inferred: Belial's arena], spelled as
/// the game's compiler left it: the centre less the view's translation, less the
/// rotated view position.
float3 centre()
{
    float4x4 v = scene::inverseView();
    return kArenaCentre - float3(v[0].w, v[1].w, v[2].w);
}

/// The ring at this pixel, @p toCentre from its centre; the noise is read twice
/// from @p uv, once still and once doubled and drifting with the clock.
public Ring ringAt(float2 uv, float3 toCentre)
{
    float2 noiseUv = mat(BelialFadeNoiseScale) * uv;
    float drift = scene::time() * kNoiseDrift;
    float still = sampleMap(env::belialNoiseMap, noiseUv).x;
    float moving = sampleMap(env::belialNoiseMap, float2(noiseUv.x * 2.0 + drift, noiseUv.y * 2.0 + drift)).x;
    float offset = (still + moving) * still * mat(BelialFadeNoiseOffsetStrenght);

    float distance = sqrt((toCentre.x * toCentre.x + toCentre.y * toCentre.y) + toCentre.z * toCentre.z) + offset;
    float radius = scene::arenaFade() * mat(BelialFadeRadio);

    float idle = saturate((kIdleEnd - scene::arenaFade()) * kIdleSlope);
    float done = saturate((scene::arenaFade() + kDoneOffset) * kDoneSlope);

    Ring r;
    r.edge = min(abs(distance - radius) / mat(BelialFadeEdgeLenght), 1.0);
    r.outside = distance >= radius ? 1.0 : 0.0;
    r.idle = smoothCurve(idle);
    r.notDone = smoothCurve(done);
    r.glow = mat(BelialFadeEdgeEmissiveIntensity) * (1.0 - r.edge);
    r.color = lerp(mat(BelialFaderEdgeColorOuter).xyz, mat(BelialFaderEdgeColorInner).xyz, r.edge);
    return r;
}

public Ring ring(float2 uv, Interpolants i)
{
    return ringAt(uv, centre() - viewToWorld(i.viewPosition()));
}

/// The albedo on the ring takes its colour.
public float3 ringAlbedo(Ring ring, float3 albedo)
{
    return lerp(lerp(ring.color, albedo, ring.edge), albedo, ring.idle);
}

/// The emission with the ring's glow added.
public float ringEmission(Ring ring, float emission) { return (emission + ring.glow) - ring.idle * ring.glow; }

/// The ring's glow alone, for a template that emits nothing.
public float glow(Ring ring) { return ring.glow - ring.idle * ring.glow; }

/// What the pass's alpha test compares: @p alpha behind the ring cut, and
/// everything cut by the dither once the sweep ends.
public float ringAlpha(Ring ring, float alpha, float threshold)
{
    float kept = alpha * ring.outside;
    return (ring.notDone >= threshold ? 1.0 : 0.0) * lerp(kept, alpha, ring.idle);
}

/// The node over a finished surface whose pass tests @p alpha.
public Surface fade(Surface s, float alpha, float2 uv, Interpolants i)
{
    Ring r = ring(uv, i);
    s.albedo = ringAlbedo(r, s.albedo);
    s.emission = ringEmission(r, s.emission);
    s.alpha = ringAlpha(r, alpha, ditherThreshold(i.position().xy));
    return s;
}

/// The same over a surface that emits nothing.
public Surface fadeDark(Surface s, float alpha, float2 uv, Interpolants i)
{
    Ring r = ring(uv, i);
    s.albedo = ringAlbedo(r, s.albedo);
    s.emission = glow(r);
    s.alpha = ringAlpha(r, alpha, ditherThreshold(i.position().xy));
    return s;
}
} // namespace diablo4::belial

/// Where the BelialFade graphs read the ring's noise, and the plain graphs' sets
/// moved up one, the noise's taking the first.
public struct BelialFadeUvs
{
    /// On the plain and layered graphs, TEXCOORD7.xy.
    public static float2 noise(Interpolants i) { return i.texcoord7().xy; }
    /// On the alpha leaves, the maps' set.
    public static float2 leafNoise(Interpolants i) { return i.texcoord11().xy; }
    /// On the leaves' depth pre-pass.
    public static float2 depthNoise(Interpolants i) { return i.texcoord10().xy; }
    /// The plain graphs' maps, a prop's sets from TEXCOORD8.
    public static env::Uvs maps(Interpolants i) { return PropLayoutAt8.uvs(i); }
    /// The emissive scene's flicker phase.
    [ForceInline] public static float flickerPhase(Interpolants i) { return i.texcoord11().x; }
};

// ---- env_layered ---------------------------------------------------------------------

/// `scene_def_gbuff_layered_2_directional_blend_BelialFade`'s sets: the mask's
/// (and the noise's) in TEXCOORD7.xy, then as `_softBlendControl`'s; with the
/// template's dither emission.
public struct Layered2Belial : IEnvLayered2Program
{
    public static Layered2Layout uvs(Interpolants i) { return Layered2Layout.plain(i); }
};

public struct EnvLayered2BelialFade : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        return belial::fade(env::layered2<Layered2Belial>(i), 1.0, BelialFadeUvs.noise(i), i);
    }
};

/// `scene_def_gbuff_layered_2_mask_blend_BelialFade`: no dither emission.
public struct EnvLayered2MaskBlendBelialFade : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        return belial::fadeDark(EnvLayered2MaskBlend.evaluate(i), 1.0, BelialFadeUvs.noise(i), i);
    }
};

/// `scene_def_gbuff_layered_directional_blend_edgeTranslucency_BelialFade`.
public struct EnvLayered1EdgeTranslucencyBelialFade : ITranslucentGraph
{
    public static Surface evaluate(Interpolants i)
    {
        return belial::fade(EnvLayered1EdgeTranslucency.evaluate(i), 1.0, BelialFadeUvs.noise(i), i);
    }

    public static float4 translucency(Surface s, Interpolants i) { return EnvLayered1EdgeTranslucency.translucency(s, i); }
};

// ---- env_basic -----------------------------------------------------------------------

/// `scene_def_gbuff_BelialFade`: `scene_def_gbuff_basic` without its HSV shift,
/// its sets in TEXCOORD8 and 9.
public struct EnvBelialFadeBasic : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float3 world = mul(scene::inverseView(), float4(i.viewPosition(), 1.0)).xyz;
        float3 worldNormal = mul((float3x3)scene::inverseView(), i.viewNormal());
        env::Uvs maps = BelialFadeUvs.maps(i);
        float4 base = sampleMap(albedo, maps.albedo);

        float3 dyed = env::worldDyed(base.rgb, world, worldNormal, maps.dyeMask);
        float3 color = saturate((matOn(EnvWorldDyeActive) ? dyed : base.rgb) * mat(EnvAlbedoBrightness));
        color = helltideDesaturate(color);

        float2 uv = maps.standard();
        float2 aoUv = uv;
        if (mat(OverrideAOUVSet) == AoUvSet.Third)
            aoUv = maps.aoThird;
        else if (mat(OverrideAOUVSet) == AoUvSet.Second)
            aoUv = maps.aoSecond;

        float threshold = ditherThreshold(i.position().xy);
        float visible = i.color0().x >= threshold ? 1.0 : 0.0;
        float alpha = saturate(mat(AlphaScalar) * base.a);

        Surface s;
        s.albedo = color;
        s.roughness = roughnessLerp(sampleMap(roughness, uv).x, mat(EnvRoughnessLerp));
        s.metal = boostedMetal(sampleMap(metal, uv).x);
        s.ao = sampleMap(ao, aoUv).x;
        s.normal = unpackNormal(sampleMap(normal, uv).xy);
        s.emission = threshold <= 0.0 ? kGlowFloor : 0.0;
        s.coverage = lerp(visible, visible * alpha, mat(EnvAlphaInfluence));
        return belial::fade(s, alpha, BelialFadeUvs.noise(i), i);
    }
};

// ---- SpeedTree -----------------------------------------------------------------------

/// `speed_tree_8_alpha_BelialFade`'s pass 0: the alpha leaves' graph (blended
/// where the permutation reads EnvBlendColor), its noise on the maps' set. The
/// pass tests no alpha: its pre-pass cut the leaves.
public struct SpeedTreeAlphaBelialFade<let kBlended : bool> : speedtree::IGraph
{
    public static speedtree::Surface evaluate(Interpolants i)
    {
        speedtree::Surface t = speedtree::alpha(i, kBlended);
        belial::Ring r = belial::ring(BelialFadeUvs.leafNoise(i), i);
        t.surface.albedo = belial::ringAlbedo(r, t.surface.albedo);
        t.surface.emission = belial::glow(r);
        return t;
    }
};

/// `speed_tree_8_alpha_BelialFade`'s depth pre-pass: the pbr pre-pass's alpha,
/// cut behind the ring. Its vertex program passes no view position, so the ring
/// is measured from the eye.
public struct SpeedTree8LeafDepthBelialFade : speedtree::IDepthGraph
{
    public static float alpha(Interpolants i)
    {
        float a = SpeedTree8LeafDepth.alpha(i);
        belial::Ring r = belial::ringAt(BelialFadeUvs.depthNoise(i), belial::centre());
        return belial::ringAlpha(r, a, ditherThreshold(i.position().xy));
    }
};

/// `scene_def_gbuff_basic_vertanim_banner_alphatest_doubleSide_BelialFade`: the
/// banner without its HSV shift or glow map; its alpha map and the noise share TEXCOORD7.
public struct EnvBannerBelialFade : ITranslucentGraph
{
    public static Surface evaluate(Interpolants i)
    {
        BannerLayout at = BannerLayout.plain(i);
        env::OwnUvs uv = at.own;
        float4 base = sampleMap(albedo, uv.maps.albedo);
        float3 color = saturate(env::bannerColor(base, 0.0, uv.maps.dyeMask, i) * mat(EnvAlbedoBrightness));
        color = helltideDesaturate(color);
        float threshold = ditherThreshold(i.position().xy);
        float a = lerp(base.a, sampleMap(env::alphaTestMap, at.alphaMap).x, mat(AlphaTextureInfluence));

        Surface s;
        s.albedo = color;
        s.roughness = roughnessLerp(sampleMap(roughness, uv.pick(uv.roughness)).x, mat(EnvRoughnessLerp));
        s.metal = boostedMetal(sampleMap(metal, uv.pick(uv.metal)).x);
        s.ao = sampleMap(ao, uv.maps.occlusion(uv.pick(uv.ao))).x;
        s.normal = unpackNormal(sampleMap(normal, uv.pick(uv.normal)).xy);
        s.emission = 0.0 >= threshold ? kGlowFloor : 0.0;
        s.coverage = ditherVisible(i, threshold);
        return belial::fade(s, saturate(mat(AlphaScalar) * a) * mat(AlphaScalar), at.alphaMap, i);
    }

    public static float4 translucency(Surface s, Interpolants i)
    {
        env::Uvs maps = BannerLayout.plain(i).own.maps;
        return env::bannerTranslucency(i, maps.albedo, maps.dyeMask);
    }
};

/// `scene_def_gbuff_basic_emissive_BelialFade`: the scene's emissive surface
/// with no exposure, its sets in TEXCOORD8 to 11.
public struct EnvSceneEmissiveBelialFade : IViewGraph
{
    public static Surface evaluate(Interpolants i)
    {
        env::Uvs maps = BelialFadeUvs.maps(i);
        float4 base = sampleMap(albedo, maps.albedo);
        float mask = env::sharpenedMask(sampleMap(emissiveMaskMap, maps.emissive).x);
        float flicker = matOn(EnvStaticUseFlicker) ? mask * mask * env::flicker(BelialFadeUvs.flickerPhase(i)) : 0.0;
        float glow = (flicker + mat(EnvEmissiveMultiplier) * mask) * dayNightEmissive();

        float3 dyed = env::worldDyed(base.rgb, worldPosition(i), viewToWorld(i.viewNormal()), maps.dyeMask);
        float3 color = matOn(EnvWorldDyeActive) ? dyed : base.rgb;
        float2 at = float2(saturate(glow), 0.0);
        float3 ramp = sampleMapWith(env::rampMap, gradientSampler, at).xyz;
        color = lerp(color, mat(EmissiveColor).xyz * ramp, mat(EmissiveColorLerp) * saturate(glow));
        color = saturate(color * mat(EnvAlbedoBrightness));

        float threshold = ditherThreshold(i.position().xy);
        glow = glow > kGlowFloor ? glow : (glow * kInvGlowFloor >= threshold ? kGlowFloor : 0.0);
        float2 uv = maps.standard();
        float visible = ditherVisible(i, threshold);
        float alpha = saturate(mat(AlphaScalar) * base.a);

        Surface s;
        s.albedo = helltideDesaturate(color);
        s.roughness = roughnessLerp(sampleMap(roughness, uv).x, mat(EnvRoughnessLerp));
        s.metal = gbuffer::encodeMetalOver(boostedMetal(sampleMap(metal, uv).x), mat(SpecularReflectance));
        s.ao = sampleMap(ao, maps.occlusion(uv)).x;
        s.normal = tangentToView(unpackNormal(sampleMap(normal, uv).xy), i);
        s.emission = glow;
        s.coverage = lerp(visible, visible * alpha, mat(EnvAlphaInfluence));
        return belial::fade(s, alpha, BelialFadeUvs.noise(i), i);
    }
};

/// The vertex half: once the sweep is all but done the piece collapses to its origin.
public struct VertexBelialCollapse : vertex::IAnim
{
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        bool done = scene::arenaFade() > belial::kCollapseAt;
        position = float3(done ? 0.0 : position.x, done ? 0.0 : position.y, done ? 0.0 : position.z);
    }
};
