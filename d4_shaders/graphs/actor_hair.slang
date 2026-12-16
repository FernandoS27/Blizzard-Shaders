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
float3 hairDyeBytes(uint row, uint column)
{
    uint packed = asuint(gActor[row][column]);
    return float3(float(packed & 255u), float((packed >> 8) & 255u), float((packed >> 16) & 255u));
}

/// The frost: as the NPCs' surface's, its coarse noise finer and the vertex mask raised
/// by a quarter.
float hairFrost(float4 obj, float2 uv0, float ao, float vertexMask)
{
    float high = d4Pow(saturate((saturate(vertexMask) + 0.25) * 2.0), 5.0);
    float coarse = d4Sample(tex46, obj.xy * 14.0).x * saturate(saturate(1.0 - d4Pow(ao, 15.0)) * high + high);
    float base = d4Sample(tex46, mad(uv0, 2.0, d4FrostScroll())).x;
    return d4ActorSurfaceState().y *
           saturate((coarse * base) * saturate(d4Pow(d4BoundsAt(obj, 2) * 1.25, 10.0)));
}

/// The coverage, dithered: kept where it reaches the blue noise (stepped by the golden
/// ratio each frame), spread about a half by the material's range.
float hairDither(float coverage, float2 screen)
{
    float noise = d4BlueNoise(screen);
    float threshold = (min(mat(DitheredAlphaNoiseRangeScale), 0.995999992) * 0.5) *
                          (frac(d4FrameCount() * kD4GoldenRatio + noise) * 2.0 - 1.0) + 0.5;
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
float hairShading(float reflectance) { return d4ByteTop3(mat(HairScattering)) + reflectance; }

float hairReflectance() { return d4ByteLow5(mat(HairSpecularReflectance)); }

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
    static float coverage(float albedoAlpha, D4Interpolants i) { return albedoAlpha * i.color0().x; }
    /// The edge mask, from |dot(view, vertex normal)|.
    static float edge(float facing) { return saturate(facing * 10.0); }
    /// The strand from its weights, @p normal the final normal (normalised).
    static float3 strand(float2 weights, float3 normal, float4 tangent, float3 bitangent, D4Interpolants i);
    /// The strand's weights on the tangent (x) and bitangent (y).
    static float2 strandWeights(D4Interpolants i);
    /// The colour toward the emissive colour by the emissive mask.
    static float3 emissiveTint(float3 color, float emMask, D4Interpolants i);
    /// The emission from the emissive mask.
    static float emissive(float emMask) { return npcHairEmissive(emMask); }
    /// The specular reflectance's bits of RT2.y.
    static float reflectance() { return hairReflectance(); }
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
    public override static float edge(float facing) { return saturate(facing / mat(HairEdgeMaskingAmount)); }
    public static float3 strand(float2 weights, float3 normal, float4 tangent, float3 bitangent, D4Interpolants i)
    {
        return weights.x * tangent.xyz + bitangent * weights.y;
    }
    public static float2 strandWeights(D4Interpolants i) { return hairStrandWeights(noiseUv(i), flowUv(i)); }
    public static float3 emissiveTint(float3 color, float emMask, D4Interpolants i)
    {
        return npcHairEmissiveTint(color, emMask, emissiveUv(i));
    }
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
    public override static float coverage(float albedoAlpha, D4Interpolants i)
    {
        return d4Sample(tex19, i.texcoord12().xy).x * i.color0().x;
    }
    public static float3 strand(float2 weights, float3 normal, float4 tangent, float3 bitangent, D4Interpolants i)
    {
        // As the cloth's flow: the bitangent scaled by the larger of its frame's two axes.
        float3 p = i.viewPosition();
        float2 uv = i.texcoord8().xy;
        float3 dp1 = d4DdxCoarse(p), dp2 = d4DdyCoarse(p);
        float2 duv1 = d4DdxCoarse(uv), duv2 = d4DdyCoarse(uv);
        float3 dp2perp = cross(dp2, normal), dp1perp = cross(normal, dp1);
        float3 frameT = dp1perp * duv2.x + dp2perp * duv1.x;
        float3 frameB = dp1perp * duv2.y + dp2perp * duv1.y;
        float invMax = 1.0 / (sqrt(max(dot(frameT, frameT), dot(frameB, frameB))) + 0.00100000005);
        return (frameB * weights.y) * invMax + weights.x * tangent.xyz;
    }
    public static float2 strandWeights(D4Interpolants i) { return hairStrandWeights(noiseUv(i), flowUv(i)); }
    public static float3 emissiveTint(float3 color, float emMask, D4Interpolants i)
    {
        return npcHairEmissiveTint(color, emMask, emissiveUv(i));
    }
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
    public static float3 strand(float2 weights, float3 normal, float4 tangent, float3 bitangent, D4Interpolants i)
    {
        return weights.x * tangent.xyz + bitangent * weights.y;
    }
    public static float2 strandWeights(D4Interpolants i)
    {
        float noise = hairNoise(noiseUv(i));
        return float2(noise + 0.219520003, noise + 1.0);
    }
    public static float3 emissiveTint(float3 color, float emMask, D4Interpolants i) { return color; }
    public override static float emissive(float emMask) { return emMask; }
    public override static float reflectance() { return 0.0627451017; }
};

/// "Hair Color Source": 1 the dye's colour, 2 the dye's times the material's, else the
/// material's.
float3 npcHairColor(uint column, float3 material)
{
    float3 dye = hairDyeBytes(8u, column) * 0.00392156886;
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

        float2 baseRaw = d4Sample(normal, L.normalUv(i)).xy * 2.0;
        float2 baseXy = baseRaw - 1.0;
        float baseZ = d4NormalZ(baseXy);
        float3 bitangent = cross(g, t.xyz) * t.w;
        float3x3 tbn = float3x3(t.xyz, bitangent, g);
        float3 nv = mul(float3(baseXy, baseZ), tbn);
        float3 vd = normalize(-p);
        float3 v = normalize(vd);

        float ao = d4Sample(ao, L.aoUv(i)).x;
        float frost = hairFrost(obj, uv0, ao, i.texcoord10().z);
        float glow = d4ActorRimGlow(normalize(nv), d4BoundsHeight(obj));

        float grad = d4Sample(tex96, uv0).x;
        float3 hair = lerp(npcHairColor(0u, mat(HairRootColor).xyz), npcHairColor(2u, mat(HairMidColor).xyz),
                           d4SmoothCurve(saturate(grad * 2.0)));
        hair = lerp(hair, npcHairColor(1u, mat(HairTipColor).xyz), d4SmoothCurve(saturate((grad - 0.5) * 2.0)));
        float4 albedoMap = d4Sample(albedo, uv0);
        float emMask = d4Sample(tex86, L.emissiveMaskUv(i)).x;
        float3 color = L.emissiveTint(albedoMap.xyz * hair, emMask, i);
        float4 over = d4ActorOverrideColor();
        color = lerp(color, over.xyz, over.w * glow);
        float wet = d4ActorWetness();
        color = d4HairWetFrosted(color, wet, frost);
        // Held off by row 59's x, where the NPCs' surface reads its y.
        float death = d4DeathDarken(mat(DeathDarkenDuration), gActor[59].x);
        float3 highlight = d4ActorHighlight(dot(v, normalize(g)));

        D4ActorHair h;
        h.surface.albedo = d4DarkenAndHighlight(color, death, highlight);
        h.surface.roughness = d4FrostedRoughness(d4WetHairRoughness(hairRoughness(L.roughnessMap(i)), wet), frost);
        h.surface.metal = 0.0;
        h.surface.ao = mat(AOMultiplier) * ao;
        h.surface.viewNormal = mul(d4FrostNormalFromRaw(baseRaw, baseXy, baseZ, frost, obj), tbn);
        h.surface.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul), L.emissive(emMask) + glow) /
                             d4Exposure(tex151, exposureSampler);
        h.surface.visible = true;
        h.surface.alpha = hairDither(L.coverage(albedoMap.w, i) * L.edge(abs(dot(vd, g))), i.position().xy);
        h.strand = L.strand(L.strandWeights(i), normalize(h.surface.viewNormal), t, bitangent, i);
        h.shading = hairShading(L.reflectance());
        h.shift = d4HairShift();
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
            float4 dissolve = d4ActorDissolve();
            float2 uv = float2(angle, (1.5 - d4BoundsAt(i.texcoord7(), 2)) - dissolve.y * 1.5);
            float4 ramp = d4SampleWith(tex159, dissolveSampler, uv);
            float noise = d4Sample(tex160, float2(i.texcoord8().x * 4.0, i.texcoord8().y * 0.5)).x;
            form = saturate(floor(ramp.y * 2.0 * (dissolve.x == 0.0 ? 1.0 - ramp.x : ramp.x) - 1.0 + noise));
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

/// A hero's colour set @p row: root to middle along @p toMid, then to the tip along @p toTip,
/// the first mix in bytes.
float3 heroHairDye(uint row, float toMid, float toTip)
{
    float3 root = hairDyeBytes(row, 0u), tip = hairDyeBytes(row, 1u), mid = hairDyeBytes(row, 2u);
    float3 midMix = (mid - root) * toMid + root;
    return ((tip - midMix) * 0.00392156886) * toTip + midMix * 0.00392156886;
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
               heroHairDye(8u, d4SmoothCurve(saturate(grad * 2.0)), d4SmoothCurve(saturate((grad - 0.5) * 2.0)));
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
        float toTip = d4SmoothCurve(saturate((grad - 0.5) * 2.0));
        return lerp(heroHairDye(8u, d4SmoothCurve(saturate(grad * 2.0)), toTip),
                    heroHairDye(9u, d4SmoothCurve(saturate(grad)), toTip), d4Sample(tex93, i.texcoord12().zw).x);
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

        float2 baseRaw = d4Sample(normal, L.normalUv(i)).xy * 2.0;
        float2 baseXy = baseRaw - 1.0;
        float baseZ = d4NormalZ(baseXy);
        float3 bitangent = cross(g, t.xyz) * t.w;
        float3x3 tbn = float3x3(t.xyz, bitangent, g);
        float3 nv = mul(float3(baseXy, baseZ), tbn);
        float3 vd = normalize(-p);
        float3 v = normalize(vd);

        float flash = d4HitFlashFresnel(nv, g, vd);
        D4ActorHitFlash hit = D4ActorHitFlash(flash, p);

        float blood = d4ActorBlood(tex161, obj, mat(BloodinessBias), mat(BloodColor).w);
        float glow = d4ActorRimGlow(normalize(nv), d4BoundsHeight(obj));

        float grad = d4Sample(tex96, uv0).x;
        float emMask = d4Sample(tex86, L.emissiveMaskUv(i)).x;
        float3 color = lerp(L.color(grad, i), hairEmissiveColor(L.emissiveUv(i)), mat(HairEmissiveColorLerp) * emMask);
        color = lerp(color, mat(BloodColor).xyz, blood);
        float4 over = d4ActorOverrideColor();
        color = lerp(color, over.xyz, over.w * glow);
        color = hit.over(color);
        float wet = d4ActorWetness();
        float ao = d4Sample(ao, L.aoUv(i)).x;
        float frost = hairFrost(obj, uv0, ao, i.texcoord10().z);
        color = d4HairWetFrosted(color, wet, frost);
        float3 highlight = d4ActorHighlight(dot(v, normalize(g)));
        float rough = d4WetHairRoughness(d4BloodiedRoughness(hairRoughness(L.roughnessMap(i)), blood), wet);
        float emissive = ((mat(HairEmissiveTextureMultiplier) * emMask) * mat(HairEmissiveMultiplier)) *
                         d4BloodEmissionScale(blood);

        D4ActorHair h;
        h.surface.albedo = d4Highlighted(color, highlight);
        h.surface.roughness = d4FrostedRoughness(rough, frost);
        h.surface.metal = 0.0;
        h.surface.ao = mat(AOMultiplier) * ao;
        h.surface.viewNormal = mul(d4FrostNormalFromRaw(baseRaw, baseXy, baseZ, frost, obj), tbn);
        h.surface.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                                 (emissive + glow) + hit.emission()) /
                             d4Exposure(tex151, exposureSampler);
        h.surface.visible = true;
        float coverage = L.coverage(i);
        if (L.cutout())
            d4Clip(coverage - 0.5);
        float dissolved = V.apply(D.alpha(coverage, d4BoundsAngle(obj), i), i);
        float edge = saturate(abs(dot(vd, g)) / mat(HairEdgeMaskingAmount));
        float strands = hairDither((dissolved * edge) * mat(AlphaBrightnessGlobal), i.position().xy);
        if (L.cutout())
            d4Clip(strands - 1.0);
        h.surface.alpha = strands;
        float2 weights = hairStrandWeights(L.noiseUv(i), L.flowUv(i));
        h.strand = weights.x * t.xyz + bitangent * weights.y;
        h.shading = hairShading(hairReflectance());
        h.shift = d4HairShift();
        return h;
    }
};
