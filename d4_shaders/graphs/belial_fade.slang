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

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// gStatic[55].x [inferred: how far the BelialFade ring has swept, 0..1].
float d4BelialFadeProgress() { return gStatic[55].x; }

/// Where the ring is for a pixel.
public struct D4BelialRing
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
float3 d4BelialCentre()
{
    float4x4 v = d4InverseView();
    return float3(-8.80000019, -8.27999973, 0.330000013) - float3(v[0].w, v[1].w, v[2].w);
}

/// The ring at this pixel, @p toCentre from its centre; the noise is read twice
/// from @p uv, once still and once doubled and drifting with the clock.
public D4BelialRing d4BelialRingAt(float2 uv, float3 toCentre)
{
    float2 noiseUv = mat(BelialFadeNoiseScale) * uv;
    float drift = d4Time() * 0.100000001;
    float still = d4Sample(tex46, noiseUv).x;
    float moving = d4Sample(tex46, float2(noiseUv.x * 2.0 + drift, noiseUv.y * 2.0 + drift)).x;
    float offset = (still + moving) * still * mat(BelialFadeNoiseOffsetStrenght);

    float distance = sqrt((toCentre.x * toCentre.x + toCentre.y * toCentre.y) + toCentre.z * toCentre.z) + offset;
    float radius = d4BelialFadeProgress() * mat(BelialFadeRadio);

    float idle = saturate((asfloat(0x3CA3D700u) - d4BelialFadeProgress()) * asfloat(0x4248000Du));
    float done = saturate((d4BelialFadeProgress() + -0.949999988) * asfloat(0xC19FFFFEu));

    D4BelialRing r;
    r.edge = min(abs(distance - radius) / mat(BelialFadeEdgeLenght), 1.0);
    r.outside = distance >= radius ? 1.0 : 0.0;
    r.idle = idle * idle * (3.0 - idle * 2.0);
    r.notDone = done * done * (3.0 - done * 2.0);
    r.glow = mat(BelialFadeEdgeEmissiveIntensity) * (1.0 - r.edge);
    r.color = lerp(mat(BelialFaderEdgeColorOuter).xyz, mat(BelialFaderEdgeColorInner).xyz, r.edge);
    return r;
}

public D4BelialRing d4BelialRing(float2 uv, D4Interpolants i)
{
    return d4BelialRingAt(uv, d4BelialCentre() - d4ViewToWorld(i.viewPosition()));
}

/// The albedo on the ring takes its colour.
public float3 d4BelialAlbedo(D4BelialRing r, float3 albedo)
{
    return lerp(lerp(r.color, albedo, r.edge), albedo, r.idle);
}

/// The emission with the ring's glow added.
public float d4BelialEmission(D4BelialRing r, float emission) { return (emission + r.glow) - r.idle * r.glow; }

/// The ring's glow alone, for a template that emits nothing.
public float d4BelialGlow(D4BelialRing r) { return r.glow - r.idle * r.glow; }

/// What the pass's alpha test compares: @p alpha behind the ring cut, and
/// everything cut by the dither once the sweep ends.
public float d4BelialAlpha(D4BelialRing r, float alpha, float threshold)
{
    float kept = alpha * r.outside;
    return (r.notDone >= threshold ? 1.0 : 0.0) * lerp(kept, alpha, r.idle);
}

/// The node over a finished surface whose pass tests @p alpha.
public D4Surface d4BelialFade(D4Surface s, float alpha, float2 uv, D4Interpolants i)
{
    D4BelialRing r = d4BelialRing(uv, i);
    s.albedo = d4BelialAlbedo(r, s.albedo);
    s.emission = d4BelialEmission(r, s.emission);
    s.alpha = d4BelialAlpha(r, alpha, d4DitherThreshold(i.position().xy));
    return s;
}

/// The same over a surface that emits nothing.
public D4Surface d4BelialFadeDark(D4Surface s, float alpha, float2 uv, D4Interpolants i)
{
    D4BelialRing r = d4BelialRing(uv, i);
    s.albedo = d4BelialAlbedo(r, s.albedo);
    s.emission = d4BelialGlow(r);
    s.alpha = d4BelialAlpha(r, alpha, d4DitherThreshold(i.position().xy));
    return s;
}

// ---- env_layered ---------------------------------------------------------------------

/// `scene_def_gbuff_layered_2_directional_blend_BelialFade`'s sets: the mask's
/// (and the noise's) in TEXCOORD7.xy, then as `_softBlendControl`'s; with the
/// template's dither emission.
public struct Layered2Belial : IEnvLayered2Program
{
    public static float2 maskUv(D4Interpolants i) { return i.texcoord7().xy; }
    public static float2 layer1Uv(D4Interpolants i, float which) { return d4LayerUv(which, i.texcoord8().xy, i.texcoord8().zw); }
    public static float2 layer2Uv(D4Interpolants i, float which) { return d4LayerUv(which, i.texcoord9().xy, i.texcoord10().xy); }
    public static float2 dyeMaskUv(D4Interpolants i) { return i.texcoord9().zw; }
    public static float2 hsvMaskUv(D4Interpolants i) { return float2(0.0, 0.0); }
    public static float2 tile(float2 uv, float2 scale, float tiling, D4Interpolants i) { return d4LayerTile(uv, scale, tiling); }
    [ForceInline] public static bool hsvShift() { return false; }
    [ForceInline] public static bool emission() { return true; }
    [ForceInline] public static bool worldPositionLine() { return false; }
};

public struct EnvLayered2BelialFade : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        return d4BelialFade(d4EnvLayered2<Layered2Belial>(i), 1.0, i.texcoord7().xy, i);
    }
};

/// `scene_def_gbuff_layered_2_mask_blend_BelialFade`: no dither emission.
public struct EnvLayered2MaskBlendBelialFade : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        return d4BelialFadeDark(EnvLayered2MaskBlend.evaluate(i), 1.0, i.texcoord7().xy, i);
    }
};

/// `scene_def_gbuff_layered_directional_blend_edgeTranslucency_BelialFade`.
public struct EnvLayered1EdgeTranslucencyBelialFade : ID4TranslucentGraph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        return d4BelialFade(EnvLayered1EdgeTranslucency.evaluate(i), 1.0, i.texcoord7().xy, i);
    }

    public static float4 translucency(D4Surface s, D4Interpolants i) { return EnvLayered1EdgeTranslucency.translucency(s, i); }
};

// ---- env_basic -----------------------------------------------------------------------

/// `scene_def_gbuff_BelialFade`: `scene_def_gbuff_basic` without its HSV shift,
/// its sets in TEXCOORD8 and 9.
public struct EnvBelialFadeBasic : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float3 world = mul(d4InverseView(), float4(i.viewPosition(), 1.0)).xyz;
        float3 worldNormal = mul((float3x3)d4InverseView(), i.viewNormal());
        float4 uv01 = i.texcoord8(), uv23 = i.texcoord9();
        float4 base = d4Sample(albedo, uv01.xy);

        float3 dyed = d4WorldDye(base.rgb, world, worldNormal, uv23.zw);
        float3 color = saturate((mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb) * mat(EnvAlbedoBrightness));
        color = lerp(color, saturate(d4LumaRec709(color)), mat(EnvDoHelltideMods) * d4HelltideDesaturation());

        float2 uv = mat(StandardTextureUVType) == 0.0 ? uv01.xy : float2(0.0, 0.0);
        float2 aoUv = uv;
        if (mat(OverrideAOUVSet) == 1.0)
            aoUv = uv23.xy;
        else if (mat(OverrideAOUVSet) == 2.0)
            aoUv = uv01.zw;

        float threshold = d4DitherThreshold(i.position().xy);
        float visible = i.color0().x >= threshold ? 1.0 : 0.0;
        float alpha = saturate(mat(AlphaScalar) * base.a);
        float roughnessLerp = mat(EnvRoughnessLerp) * 2.0;
        float2 n = d4Sample(normal, uv).xy * 2.0 - 1.0;

        D4Surface s;
        s.albedo = color;
        s.roughness = lerp(d4Sample(roughness, uv).x * saturate(roughnessLerp), 1.0, saturate(roughnessLerp - 1.0));
        s.metal = saturate(d4Sample(metal, uv).x * 1.20000005);
        s.ao = d4Sample(ao, aoUv).x;
        s.normal = float3(n, sqrt(max(1.0 - n.x * n.x - n.y * n.y, 0.0)));
        s.emission = threshold <= 0.0 ? 0.00499999989 : 0.0;
        s.coverage = lerp(visible, visible * alpha, mat(EnvAlphaInfluence));
        return d4BelialFade(s, alpha, i.texcoord7().xy, i);
    }
};

// ---- SpeedTree -----------------------------------------------------------------------

/// `speed_tree_8_alpha_BelialFade`'s pass 0: the alpha leaves' graph (blended
/// where the permutation reads EnvBlendColor), its noise on the maps' set. The
/// pass tests no alpha: its pre-pass cut the leaves.
public struct SpeedTreeAlphaBelialFade<let kBlended : bool> : ID4SpeedTreeGraph
{
    public static D4SpeedTreeSurface evaluate(D4Interpolants i)
    {
        D4SpeedTreeSurface t = d4SpeedTreeAlpha(i, kBlended);
        D4BelialRing r = d4BelialRing(i.texcoord11().xy, i);
        t.surface.albedo = d4BelialAlbedo(r, t.surface.albedo);
        t.surface.emission = d4BelialGlow(r);
        return t;
    }
};

/// `speed_tree_8_alpha_BelialFade`'s depth pre-pass: the pbr pre-pass's alpha,
/// cut behind the ring. Its vertex program passes no view position, so the ring
/// is measured from the eye.
public struct SpeedTree8LeafDepthBelialFade : ID4SpeedTreeDepthGraph
{
    public static float alpha(D4Interpolants i)
    {
        float a = SpeedTree8LeafDepth.alpha(i);
        D4BelialRing r = d4BelialRingAt(i.texcoord10().xy, d4BelialCentre());
        return d4BelialAlpha(r, a, d4DitherThreshold(i.position().xy));
    }
};

/// `scene_def_gbuff_basic_vertanim_banner_alphatest_doubleSide_BelialFade`: the
/// banner without its HSV shift or glow map; its alpha map and the noise share TEXCOORD7.
public struct EnvBannerBelialFade : ID4TranslucentGraph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float2 uv = i.texcoord10().zw;
        float4 base = d4Sample(albedo, uv);
        float3 color = saturate(d4BannerColor<BannerGlowNone>(base, 0.0, i) * mat(EnvAlbedoBrightness));
        color = lerp(color, saturate(d4LumaRec709(color)), mat(EnvDoHelltideMods) * d4HelltideDesaturation());
        float threshold = d4DitherThreshold(i.position().xy);
        float a = lerp(base.a, d4Sample(tex19, i.texcoord7().xy).x, mat(AlphaTextureInfluence));
        float4 aoSets = i.texcoord11();

        D4Surface s;
        s.albedo = color;
        s.roughness = d4RoughnessLerp(d4Sample(roughness, d4StandardUv(uv, i.texcoord13().xy)).x, mat(EnvRoughnessLerp));
        s.metal = saturate(d4Sample(metal, d4StandardUv(uv, i.texcoord9().xy)).x * 1.20000005);
        s.ao = d4Sample(ao, d4AoUv(d4StandardUv(uv, i.texcoord9().zw), aoSets.zw, aoSets.xy)).x;
        s.normal = d4UnpackNormal(d4Sample(normal, d4StandardUv(uv, i.texcoord12().xy)).xy);
        s.emission = 0.0 >= threshold ? 0.00499999989 : 0.0;
        s.coverage = d4DitherVisible(i, threshold);
        return d4BelialFade(s, saturate(mat(AlphaScalar) * a) * mat(AlphaScalar), i.texcoord7().xy, i);
    }

    public static float4 translucency(D4Surface s, D4Interpolants i)
    {
        return d4BannerTranslucency(i, i.texcoord10().zw, i.texcoord12().zw);
    }
};

/// `scene_def_gbuff_basic_emissive_BelialFade`: the scene's emissive surface
/// with no exposure, its sets in TEXCOORD8 to 11.
public struct EnvSceneEmissiveBelialFade : ID4ViewGraph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float4 uv01 = i.texcoord8(), uv23 = i.texcoord9();
        float4 base = d4Sample(albedo, uv01.xy);
        float mask = d4SharpenedMask(d4Sample(tex86, i.texcoord10().xy).x);
        float flicker = mat(EnvStaticUseFlicker) > 0.5 ? mask * mask * d4EnvFlicker(i.texcoord11().x) : 0.0;
        float glow = (flicker + mat(EnvEmissiveMultiplier) * mask) *
                     lerp(mat(EmissiveMultiplierNight), mat(EmissiveMultiplierDay), d4Wetness().x);

        float3 dyed = d4WorldDye(base.rgb, d4WorldPosition(i), d4ViewToWorld(i.viewNormal()), uv23.zw);
        float3 color = mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb;
        float2 at = float2(saturate(glow), 0.0);
        float2 g = d4GradientScale();
        float3 ramp = tex89.SampleGrad(gradientSampler, at, d4DdxCoarse(at) * g.x, d4DdyCoarse(at) * g.y).xyz;
        color = lerp(color, mat(EmissiveColor).xyz * ramp, mat(EmissiveColorLerp) * saturate(glow));
        color = saturate(color * mat(EnvAlbedoBrightness));

        float threshold = d4DitherThreshold(i.position().xy);
        glow = glow > 0.00499999989 ? glow : (glow * 200.0 >= threshold ? 0.00499999989 : 0.0);
        float2 uv = mat(StandardTextureUVType) == 0.0 ? uv01.xy : float2(0.0, 0.0);
        float visible = d4DitherVisible(i, threshold);
        float alpha = saturate(mat(AlphaScalar) * base.a);

        D4Surface s;
        s.albedo = lerp(color, saturate(d4LumaRec709(color)), mat(EnvDoHelltideMods) * d4HelltideDesaturation());
        s.roughness = d4RoughnessLerp(d4Sample(roughness, uv).x, mat(EnvRoughnessLerp));
        s.metal = round(saturate(d4Sample(metal, uv).x * 1.20000005) * 7.0) * 0.125490203 +
                  round(mat(SpecularReflectance) * 31.0) * 0.00392156886;
        s.ao = d4Sample(ao, d4AoUv(uv, uv23.xy, uv01.zw)).x;
        s.normal = d4TangentToView(d4UnpackNormal(d4Sample(normal, uv).xy), i);
        s.emission = glow;
        s.coverage = lerp(visible, visible * alpha, mat(EnvAlphaInfluence));
        return d4BelialFade(s, alpha, i.texcoord7().xy, i);
    }
};

/// The vertex half: once the sweep is all but done the piece collapses to its origin.
public struct VertexBelialCollapse : ID4VertexAnim
{
    public static bool lastPose() { return true; }
    public static void displace(D4VertexIn v, bool last, inout float3 p, inout float3 n)
    {
        bool done = d4BelialFadeProgress() > 0.949999988;
        p = float3(done ? 0.0 : p.x, done ? 0.0 : p.y, done ? 0.0 : p.z);
    }
};
