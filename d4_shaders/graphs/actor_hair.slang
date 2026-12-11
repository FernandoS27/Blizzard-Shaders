// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Hair (`npc_hair`, `npc_hair_uv2Color`, `mount_hair`, `hero_hair_high`, `hero_hair_2uv`): the
// strands' colour from root to tip along a gradient map, the hair shading model's
// strand direction from a flow map and a noise, and coverage dithered against the
// blue noise. The NPCs' take their colours from the material or the dyes and darken
// once dead; the heroes' from the dyes alone, with the hit flash and blood.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

// The strands' gradient, root to tip (96), and `_2uv`'s mask between its two colour
// sets (93).
#ifdef D4_VK_BINDINGS
#define D4_HAIR_ROLE(id) \
    [[vk::binding(D4_VK_T_tex##id, 1)]] Texture2D<float4> tex##id : register(D4_T_tex##id);
#else
#define D4_HAIR_ROLE(id) \
    Texture2D<float4> tex##id : register(D4_T_tex##id);
#endif
#ifndef D4_T_tex93
#define D4_T_tex93 t0
#endif
#ifndef D4_T_tex96
#define D4_T_tex96 t0
#endif
D4_HAIR_ROLE(93)
D4_HAIR_ROLE(96)

/// CBActor rows 8 and 9: the hair's colour sets (an NPC's one, `_2uv`'s two) as RGB8
/// bytes, root (x), tip (y) and middle (z) [inferred: the dyes; writer not traced].
float3 hairDyeBytes(uint row, uint k)
{
    uint c = asuint(gActor[row][k]);
    return float3(float(c & 255u), float((c >> 8) & 255u), float((c >> 16) & 255u));
}

/// The frost: as the NPCs' surface's, its coarse noise finer and the vertex mask raised
/// by a quarter.
float hairFrost(float4 obj, float2 uv0, float ao, float vertexMask)
{
    float high = exp2(log2(saturate((saturate(vertexMask) + 0.25) * 2.0)) * 5.0);
    float coarse = d4Sample(tex46, obj.xy * 14.0).x * saturate(saturate(1.0 - exp2(log2(ao) * 15.0)) * high + high);
    float base = d4Sample(tex46, mad(uv0, 2.0, d4FrostScroll())).x;
    return d4ActorSurfaceState().y *
           saturate((coarse * base) * saturate(exp2(log2(d4BoundsAt(obj, 2) * 1.25) * 10.0)));
}

/// The tangent-space normal bent toward the ice map by the frost.
float3 hairFrostBend(float2 nbRaw, float2 nb, float zb, float4 obj, float frost)
{
    float2 ice = d4Sample(tex49, obj.xy * 3.0).xy;
    float2 iceN = ice * 2.0 - 1.0;
    return float3(frost * ((0.800000012 - nbRaw.x) + ice.x * 0.400000006) + nb.x,
                  frost * ((0.800000012 - nbRaw.y) + ice.y * 0.400000006) + nb.y,
                  frost * ((1.0 - zb) + (sqrt(max(1.0 - iceN.x * iceN.x - iceN.y * iceN.y, 0.0)) - 1.0) * 0.200000003) + zb);
}

/// The coverage, dithered: kept where it reaches the blue noise (stepped by the golden
/// ratio each frame), spread about a half by the material's range.
float hairDither(float coverage, float2 screen)
{
    float noise = blueNoise.SampleLevel(d4Sampler1, screen * 0.015625, 0.0).x;
    float threshold = (min(mat(DitheredAlphaNoiseRangeScale), 0.995999992) * 0.5) *
                          (frac(d4FrameCount() * 1.61802995 + noise) * 2.0 - 1.0) + 0.5;
    return coverage >= threshold ? 1.0 : 0.0;
}

/// The strand's weights on the tangent (x) and bitangent (y): the flow map's, and a noise.
float2 hairStrandWeights(float2 noiseUv, float2 flowUv)
{
    float noise = (d4Sample(tex97, noiseUv).x * 2.0 - 1.0) * mat(HairNoiseScale) - 1.0;
    float2 flow = d4Sample(tex88, flowUv).xy * 2.0;
    return float2(noise + flow.x, noise + flow.y);
}

/// The noise alone, on the hair's noise map.
float hairNoise(float2 noiseUv) { return (d4Sample(tex97, noiseUv).x * 2.0 - 1.0) * mat(HairNoiseScale); }

/// "Hair Emissive Color Source": 1 the emissive colour map, else the material's colour.
float3 hairEmissiveColor(float2 uv)
{
    float source = mat(HairEmissiveColorSource);
    return source == 0.0 ? mat(HairEmissiveColor).xyz
                         : (source == 1.0 ? d4Sample(tex13, uv).xyz : mat(HairEmissiveColor).xyz);
}

/// "Hair Roughness Source": 1 the roughness map (@p map, 0 where the program has none),
/// else the material's roughness.
float hairRoughness(float map)
{
    float source = mat(HairRoughnessSource);
    return source == 0.0 ? mat(HairRoughness) : (source == 1.0 ? map : mat(HairRoughness));
}

/// RT2.y: the scattering's three bits over @p reflectance, the specular reflectance's five.
float hairShading(float reflectance) { return round(mat(HairScattering) * 7.0) * 0.125490203 + reflectance; }

float hairReflectance() { return round(mat(HairSpecularReflectance) * 31.0) * 0.00392156886; }

/// Where a hair program's maps sit.
public interface IHairUvs
{
    static float2 normalUv(D4Interpolants i);
    static float2 aoUv(D4Interpolants i);
    static float2 emissiveMaskUv(D4Interpolants i);
    static float2 emissiveUv(D4Interpolants i);
    static float2 noiseUv(D4Interpolants i);
    static float2 flowUv(D4Interpolants i);
    /// The roughness map's red, 0 where the program has none.
    static float roughnessMap(D4Interpolants i);
}

/// An NPC hair program's maps, coverage and strand frame.
public interface INpcHairLayout : IHairUvs
{
    /// The coverage, before the facing's edge mask (@p albedoAlpha the albedo map's).
    static float coverage(float albedoAlpha, D4Interpolants i);
    /// The edge mask, from |dot(view, vertex normal)|.
    static float edge(float facing);
    /// The strand from its weights, @p n the final normal (normalised).
    static float3 strand(float2 w, float3 n, float4 t, float3 bitangent, D4Interpolants i);
    /// The strand's weights on the tangent (x) and bitangent (y).
    static float2 strandWeights(D4Interpolants i);
    /// The colour toward the emissive colour by the emissive mask.
    static float3 emissiveTint(float3 color, float emMask, D4Interpolants i);
    /// The emission from the emissive mask.
    static float emissive(float emMask);
    /// The specular reflectance's bits of RT2.y.
    static float reflectance();
}

/// The NPCs' emissive colour and emission, and their strands' flow map.
float3 npcHairEmissiveTint(float3 color, float emMask, float2 uv)
{
    return lerp(color, hairEmissiveColor(uv), mat(HairEmissiveColorLerp) * emMask);
}
float npcHairEmissive(float emMask) { return (mat(HairEmissiveTextureMultiplier) * emMask) * mat(HairEmissiveMultiplier); }

/// `npc_hair`: coverage the albedo's alpha, strands along the vertex tangent frame.
public struct NpcHairStandard : INpcHairLayout
{
    public static float2 normalUv(D4Interpolants i) { return i.texcoord12().zw; }
    public static float2 aoUv(D4Interpolants i) { return i.texcoord11().zw; }
    public static float2 emissiveMaskUv(D4Interpolants i) { return i.texcoord13().zw; }
    public static float2 emissiveUv(D4Interpolants i) { return i.texcoord13().xy; }
    public static float2 noiseUv(D4Interpolants i) { return i.texcoord12().xy; }
    public static float2 flowUv(D4Interpolants i) { return i.texcoord11().xy; }
    public static float roughnessMap(D4Interpolants i) { return 0.0; }
    public static float coverage(float albedoAlpha, D4Interpolants i) { return albedoAlpha * i.color0().x; }
    public static float edge(float facing) { return saturate(facing / mat(HairEdgeMaskingAmount)); }
    public static float3 strand(float2 w, float3 n, float4 t, float3 bitangent, D4Interpolants i)
    {
        return w.x * t.xyz + bitangent * w.y;
    }
    public static float2 strandWeights(D4Interpolants i) { return hairStrandWeights(noiseUv(i), flowUv(i)); }
    public static float3 emissiveTint(float3 color, float emMask, D4Interpolants i)
    {
        return npcHairEmissiveTint(color, emMask, emissiveUv(i));
    }
    public static float emissive(float emMask) { return npcHairEmissive(emMask); }
    public static float reflectance() { return hairReflectance(); }
};

/// `npc_hair_uv2Color`: an opacity map and a roughness map; the edge mask's amount fixed
/// (its default, 0.1); strands along the first UV's screen-space bitangent.
public struct NpcHairUv2 : INpcHairLayout
{
    public static float2 normalUv(D4Interpolants i) { return i.texcoord12().zw; }
    public static float2 aoUv(D4Interpolants i) { return i.texcoord11().zw; }
    public static float2 emissiveMaskUv(D4Interpolants i) { return i.texcoord13().xy; }
    public static float2 emissiveUv(D4Interpolants i) { return i.texcoord14().xy; }
    public static float2 noiseUv(D4Interpolants i) { return i.texcoord11().xy; }
    public static float2 flowUv(D4Interpolants i) { return i.texcoord13().zw; }
    public static float roughnessMap(D4Interpolants i) { return d4Sample(roughness, i.texcoord14().zw).x; }
    public static float coverage(float albedoAlpha, D4Interpolants i)
    {
        return d4Sample(tex19, i.texcoord12().xy).x * i.color0().x;
    }
    public static float edge(float facing) { return saturate(facing * 10.0); }
    public static float3 strand(float2 w, float3 n, float4 t, float3 bitangent, D4Interpolants i)
    {
        // As the cloth's flow: the bitangent scaled by the larger of its frame's two axes.
        float3 p = i.viewPosition();
        float2 uv = i.texcoord8().xy;
        float3 dp1 = d4DdxCoarse(p), dp2 = d4DdyCoarse(p);
        float2 duv1 = d4DdxCoarse(uv), duv2 = d4DdyCoarse(uv);
        float3 dp2perp = cross(dp2, n), dp1perp = cross(n, dp1);
        float3 tu = dp1perp * duv2.x + dp2perp * duv1.x;
        float3 b = dp1perp * duv2.y + dp2perp * duv1.y;
        float invMax = 1.0 / (sqrt(max(dot(tu, tu), dot(b, b))) + 0.00100000005);
        return (b * w.y) * invMax + w.x * t.xyz;
    }
    public static float2 strandWeights(D4Interpolants i) { return hairStrandWeights(noiseUv(i), flowUv(i)); }
    public static float3 emissiveTint(float3 color, float emMask, D4Interpolants i)
    {
        return npcHairEmissiveTint(color, emMask, emissiveUv(i));
    }
    public static float emissive(float emMask) { return npcHairEmissive(emMask); }
    public static float reflectance() { return hairReflectance(); }
};

/// `mount_hair`: the material's colours alone, a roughness map; no emissive colour, the
/// mask the emission itself; no flow map (its default, folded into the noise) and the
/// reflectance at its default, 0.5; the edge mask's amount fixed as `_uv2Color`'s.
public struct MountHair : INpcHairLayout
{
    public static float2 normalUv(D4Interpolants i) { return i.texcoord12().xy; }
    public static float2 aoUv(D4Interpolants i) { return i.texcoord11().xy; }
    public static float2 emissiveMaskUv(D4Interpolants i) { return i.texcoord12().zw; }
    public static float2 emissiveUv(D4Interpolants i) { return i.texcoord12().zw; }
    public static float2 noiseUv(D4Interpolants i) { return i.texcoord11().zw; }
    public static float2 flowUv(D4Interpolants i) { return i.texcoord11().zw; }
    public static float roughnessMap(D4Interpolants i) { return d4Sample(roughness, i.texcoord13().xy).x; }
    public static float coverage(float albedoAlpha, D4Interpolants i) { return albedoAlpha * i.color0().x; }
    public static float edge(float facing) { return saturate(facing * 10.0); }
    public static float3 strand(float2 w, float3 n, float4 t, float3 bitangent, D4Interpolants i)
    {
        return w.x * t.xyz + bitangent * w.y;
    }
    public static float2 strandWeights(D4Interpolants i)
    {
        float noise = hairNoise(noiseUv(i));
        return float2(noise + 0.219520003, noise + 1.0);
    }
    public static float3 emissiveTint(float3 color, float emMask, D4Interpolants i) { return color; }
    public static float emissive(float emMask) { return emMask; }
    public static float reflectance() { return 0.0627451017; }
};

/// "Hair Color Source": 1 the dye's colour, 2 the dye's times the material's, else the
/// material's.
float3 npcHairColor(uint k, float3 material)
{
    float3 dye = hairDyeBytes(8u, k) * 0.00392156886;
    float source = mat(HairColorSource);
    return source == 0.0 ? material : (source == 1.0 ? dye : (source == 2.0 ? dye * material : material));
}

/// An NPC's hair: the strands' colour times the albedo, toward the emissive colour; the
/// override colour, wetness, frost and the death darkening.
public struct NpcHair<L : INpcHairLayout> : ID4ActorHairGraph
{
    public static D4ActorHair evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 t = i.viewTangent();
        float4 obj = i.texcoord7();
        float2 uv0 = i.texcoord8().xy;

        float2 nbRaw = d4Sample(normal, L.normalUv(i)).xy * 2.0;
        float2 nb = nbRaw - 1.0;
        float zb = sqrt(max(1.0 - nb.x * nb.x - nb.y * nb.y, 0.0));
        float3 bitangent = cross(g, t.xyz) * t.w;
        float3x3 tbn = float3x3(t.xyz, bitangent, g);
        float3 nv = mul(float3(nb, zb), tbn);
        float3 vd = normalize(-p);
        float3 v = normalize(vd);

        float ao = d4Sample(ao, L.aoUv(i)).x;
        float frost = hairFrost(obj, uv0, ao, i.texcoord10().z);
        float glow = d4ActorRimGlow(normalize(nv), d4BoundsHeight(obj));

        float grad = d4Sample(tex96, uv0).x;
        float3 hair = lerp(npcHairColor(0u, mat(HairRootColor).xyz), npcHairColor(2u, mat(HairMidColor).xyz),
                           heroSmooth01(saturate(grad * 2.0)));
        hair = lerp(hair, npcHairColor(1u, mat(HairTipColor).xyz), heroSmooth01(saturate((grad - 0.5) * 2.0)));
        float4 albedoMap = d4Sample(albedo, uv0);
        float emMask = d4Sample(tex86, L.emissiveMaskUv(i)).x;
        float3 color = L.emissiveTint(albedoMap.xyz * hair, emMask, i);
        float4 over = d4ActorOverrideColor();
        color = lerp(color, over.xyz, over.w * glow);
        float wet = saturate(d4ActorSurfaceState().x + mat(WetnessBias));
        color = lerp((1.0 - wet * 0.649999976) * color, float3(0.267358005, 0.363604009, 0.388909996), frost);
        float dying = saturate(d4AppearanceAge() / mat(DeathDarkenDuration));
        // Held off by row 59's x, where the NPCs' surface reads its y.
        float death = saturate(dying * dying * (3.0 - dying * 2.0)) * (1.0 - floor(saturate(gActor[59].x * 10000.0)));
        float3 highlight = d4HighlightColor() * exp2(log2(1.0 - dot(v, normalize(g))) * mat(ChrHighlightFresnelPower));

        D4ActorHair h;
        h.surface.albedo = mad(0.25, highlight, lerp(color, mat(DeathDarkenMultiplier) * color, death));
        h.surface.roughness = lerp(hairRoughness(L.roughnessMap(i)) * (1.0 - wet * 0.600000024), 0.800000012, frost);
        h.surface.metal = 0.0;
        h.surface.ao = mat(AOMultiplier) * ao;
        h.surface.viewNormal = mul(hairFrostBend(nbRaw, nb, zb, obj, frost), tbn);
        h.surface.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul), L.emissive(emMask) + glow) /
                             d4Exposure(tex151, exposureSampler);
        h.surface.visible = true;
        h.surface.alpha = hairDither(L.coverage(albedoMap.w, i) * L.edge(abs(dot(vd, g))), i.position().xy);
        h.strand = L.strand(L.strandWeights(i), normalize(h.surface.viewNormal), t, bitangent, i);
        h.shading = hairShading(L.reflectance());
        h.shift = mat(HairHighlightShift) * 0.104719996;
        return h;
    }
};

/// The druid form's dissolve as the heroes' surface's (HeroDissolveDruid), on the hair's
/// maps: the ramp 159, the noise 160.
public struct HairDissolveDruid : IHeroDissolve
{
    public static float alpha(float coverage, float angle, D4Interpolants i)
    {
        float form = 0.0;
        if (mat(OverrideDruidForm) == 0.0)
        {
            float4 d = d4ActorDissolve();
            float2 uv = float2(angle, (1.5 - d4BoundsAt(i.texcoord7(), 2)) - d.y * 1.5);
            float4 ramp = tex159.SampleGrad(dissolveSampler, uv, d4DdxCoarse(uv) * d4GradientScale().x,
                                            d4DdyCoarse(uv) * d4GradientScale().y);
            float noise = d4Sample(tex160, float2(i.texcoord8().x * 4.0, i.texcoord8().y * 0.5)).x;
            form = saturate(floor(ramp.y * 2.0 * (d.x == 0.0 ? 1.0 - ramp.x : ramp.x) - 1.0 + noise));
        }
        else if (mat(OverrideDruidForm) == 1.0)
        {
            form = 1.0;
        }
        float alpha = saturate(form * coverage);
        d4Clip(alpha - 0.25);
        return alpha;
    }
};

/// A hero hair program's maps, colour and coverage.
public interface IHeroHairLayout : IHairUvs
{
    /// The strands' colour before the emissive colour, from the gradient @p grad.
    static float3 color(float grad, D4Interpolants i);
    /// The opacity map's red times the vertex colour's.
    static float coverage(D4Interpolants i);
    /// Whether coverage under a half, and dithered-out strands, are cut before the alpha test.
    static bool cutout();
}

/// A hero's colour set @p row: root to middle along @p s1, then to the tip along @p s2,
/// the first mix in bytes.
float3 heroHairDye(uint row, float s1, float s2)
{
    float3 root = hairDyeBytes(row, 0u), tip = hairDyeBytes(row, 1u), mid = hairDyeBytes(row, 2u);
    float3 c = (mid - root) * s1 + root;
    return ((tip - c) * 0.00392156886) * s2 + c * 0.00392156886;
}

/// `hero_hair_high`: the albedo map times the dye; cut out.
public struct HeroHairHigh : IHeroHairLayout
{
    public static float2 normalUv(D4Interpolants i) { return i.texcoord13().xy; }
    public static float2 aoUv(D4Interpolants i) { return i.texcoord12().xy; }
    public static float2 emissiveMaskUv(D4Interpolants i) { return i.texcoord13().zw; }
    public static float2 emissiveUv(D4Interpolants i) { return i.texcoord14().zw; }
    public static float2 noiseUv(D4Interpolants i) { return i.texcoord11().xy; }
    public static float2 flowUv(D4Interpolants i) { return i.texcoord14().xy; }
    public static float roughnessMap(D4Interpolants i) { return 0.0; }
    public static float3 color(float grad, D4Interpolants i)
    {
        return d4Sample(albedo, i.texcoord11().zw).xyz *
               heroHairDye(8u, heroSmooth01(saturate(grad * 2.0)), heroSmooth01(saturate((grad - 0.5) * 2.0)));
    }
    public static float coverage(D4Interpolants i) { return d4Sample(tex19, i.texcoord12().zw).x * i.color0().x; }
    public static bool cutout() { return true; }
};

/// `hero_hair_2uv`: no albedo map; two colour sets mixed by a mask (the second's middle
/// along the gradient undoubled); a roughness map.
public struct HeroHair2Uv : IHeroHairLayout
{
    public static float2 normalUv(D4Interpolants i) { return i.texcoord8().xy; }
    public static float2 aoUv(D4Interpolants i) { return i.texcoord11().xy; }
    public static float2 emissiveMaskUv(D4Interpolants i) { return i.texcoord13().zw; }
    public static float2 emissiveUv(D4Interpolants i) { return i.texcoord13().xy; }
    public static float2 noiseUv(D4Interpolants i) { return i.texcoord11().zw; }
    public static float2 flowUv(D4Interpolants i) { return i.texcoord8().xy; }
    public static float roughnessMap(D4Interpolants i) { return d4Sample(roughness, i.texcoord14().xy).x; }
    public static float3 color(float grad, D4Interpolants i)
    {
        float s2 = heroSmooth01(saturate((grad - 0.5) * 2.0));
        return lerp(heroHairDye(8u, heroSmooth01(saturate(grad * 2.0)), s2),
                    heroHairDye(9u, heroSmooth01(saturate(grad)), s2), d4Sample(tex93, i.texcoord12().zw).x);
    }
    public static float coverage(D4Interpolants i) { return d4Sample(tex19, i.texcoord12().xy).x * i.color0().x; }
    public static bool cutout() { return false; }
};

/// A hero's hair: the dyed strands toward the emissive colour, then blood, the override
/// colour and the hit flash as the heroes' surface lays them; wetness and frost. The
/// coverage goes through the druid dissolve and the clipping volume before its dither.
public struct HeroHair<D : IHeroDissolve, L : IHeroHairLayout, V : IClipVolume> : ID4ActorHairGraph
{
    public static D4ActorHair evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 t = i.viewTangent();
        float4 obj = i.texcoord7();
        float2 uv0 = i.texcoord8().xy;

        float2 nbRaw = d4Sample(normal, L.normalUv(i)).xy * 2.0;
        float2 nb = nbRaw - 1.0;
        float zb = sqrt(max(1.0 - nb.x * nb.x - nb.y * nb.y, 0.0));
        float3 bitangent = cross(g, t.xyz) * t.w;
        float3x3 tbn = float3x3(t.xyz, bitangent, g);
        float3 nv = mul(float3(nb, zb), tbn);
        float3 vd = normalize(-p);
        float3 v = normalize(vd);

        // The hit flash's fresnel, the mapped normal leaning the geometric one by the influence.
        float3 hn = float3(nv.z * g.x + nv.x * g.z, nv.z * g.y + nv.y * g.z, nv.z * g.z);
        float3 flashN = (normalize(hn) - g) * mat(HitFlashNormalMapInfluence) + g;
        float flash = saturate(exp2(log2(abs(dot(vd, flashN))) * mat(HitFlashFresnelPower)) * mat(HitFlashFresnelSlope));
        float4 hf = d4HitFlash();
        float flashAmount = (hf.w * exp2(log2(saturate(d4HitFlashByMode(hf.z, flash))) * hf.y)) * hf.x;
        float flashBoosted = d4Wetness().x * (flashAmount * (d4HitFlashTintShape().z + 1.0) - flashAmount) + flashAmount;
        float tintWeight = exp2(log2(saturate(d4HitFlashByMode(d4HitFlashTintShape().y, flash))) * hf.y);

        float blood = d4ActorBlood(tex161, obj, mat(BloodinessBias), mat(BloodColor).w);
        float glow = d4ActorRimGlow(normalize(nv), d4BoundsHeight(obj));

        float grad = d4Sample(tex96, uv0).x;
        float emMask = d4Sample(tex86, L.emissiveMaskUv(i)).x;
        float3 color = lerp(L.color(grad, i), hairEmissiveColor(L.emissiveUv(i)), mat(HairEmissiveColorLerp) * emMask);
        color = lerp(color, mat(BloodColor).xyz, blood);
        float4 over = d4ActorOverrideColor();
        color = lerp(color, over.xyz, over.w * glow);
        float flashMix = saturate(flashBoosted);
        float3 flashColor = mat(ColorHitflashEnabled) > 0.5 ? d4HitFlashColor() : float3(0.0, 0.0, 0.0);
        float3 tinted = saturate((d4HitFlashTint() - 1.0) * tintWeight + 1.0) * color;
        float proximity = d4HitProximity(p, mat(UseHitFlashProximityMask), mat(HitFlashProximityDistance));
        color = proximity * ((tinted - color) + (flashColor - tinted) * flashMix) + color;
        float wet = saturate(d4ActorSurfaceState().x + mat(WetnessBias));
        float ao = d4Sample(ao, L.aoUv(i)).x;
        float frost = hairFrost(obj, uv0, ao, i.texcoord10().z);
        color = lerp((1.0 - wet * 0.649999976) * color, float3(0.267358005, 0.363604009, 0.388909996), frost);
        float3 highlight = d4HighlightColor() * exp2(log2(1.0 - dot(v, normalize(g))) * mat(ChrHighlightFresnelPower));
        float rough = lerp(hairRoughness(L.roughnessMap(i)), 0.100000001, blood) * (1.0 - wet * 0.600000024);
        float emissive = ((mat(HairEmissiveTextureMultiplier) * emMask) * mat(HairEmissiveMultiplier)) *
                         (1.0 - clamp(blood, 0.0, 1.0) * 0.920000017);

        D4ActorHair h;
        h.surface.albedo = mad(0.25, highlight, color);
        h.surface.roughness = lerp(rough, 0.800000012, frost);
        h.surface.metal = 0.0;
        h.surface.ao = mat(AOMultiplier) * ao;
        h.surface.viewNormal = mul(hairFrostBend(nbRaw, nb, zb, obj, frost), tbn);
        h.surface.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                                 (emissive + glow) + proximity * flashBoosted) /
                             d4Exposure(tex151, exposureSampler);
        h.surface.visible = true;
        float coverage = L.coverage(i);
        if (L.cutout())
            d4Clip(coverage - 0.5);
        float a = V.apply(D.alpha(coverage, d4BoundsAngle(obj), i), i);
        float edge = saturate(abs(dot(vd, g)) / mat(HairEdgeMaskingAmount));
        float strands = hairDither((a * edge) * mat(AlphaBrightnessGlobal), i.position().xy);
        if (L.cutout())
            d4Clip(strands - 1.0);
        h.surface.alpha = strands;
        float2 w = hairStrandWeights(L.noiseUv(i), L.flowUv(i));
        h.strand = w.x * t.xyz + bitangent * w.y;
        h.shading = hairShading(hairReflectance());
        h.shift = mat(HairHighlightShift) * 0.104719996;
        return h;
    }
};
