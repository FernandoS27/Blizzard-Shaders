// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The items' standard surface (`item_opaque` and its alpha-test, dithered and
// vertex-animation variants).

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name
// The CBMatTex row of the emissive colour map's transform (the translator's, as read).
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// Where an item variant's maps sit among its interpolants.
public struct ItemUvs
{
    public float2 metal, albedo, ao, normal;
    public float2 detail1, detail2, detail3, mask;
    public float2 opacity, emissive, emissiveColor;
};

/// Metal and albedo, AO and normal, the detail sets (the dye mask last), then the opacity
/// mask, the emissive fresnel map and the emissive colour map.
ItemUvs itemUvs(float4 base, float4 aoNormal, float4 details, float4 details2, float2 opacity, float2 emissive,
                float2 emissiveColor)
{
    ItemUvs uv;
    uv.metal = base.xy;
    uv.albedo = base.zw;
    uv.ao = aoNormal.xy;
    uv.normal = aoNormal.zw;
    uv.detail1 = details.xy;
    uv.detail2 = details.zw;
    uv.detail3 = details2.xy;
    uv.mask = details2.zw;
    uv.opacity = opacity;
    uv.emissive = emissive;
    uv.emissiveColor = emissiveColor;
    return uv;
}

public interface IItemLayout
{
    static ItemUvs uvs(Interpolants i);
}

public struct ItemLayoutStandard : IItemLayout
{
    public static ItemUvs uvs(Interpolants i)
    {
        return itemUvs(i.texcoord10(), i.texcoord11(), i.texcoord12(), i.texcoord13(), i.texcoord14().xy,
                       i.texcoord14().zw, i.texcoord15().xy);
    }
};

/// `_vertanim_pulse`: no opacity mask, so the emissive maps move up.
public struct ItemLayoutPulse : IItemLayout
{
    public static ItemUvs uvs(Interpolants i)
    {
        return itemUvs(i.texcoord10(), i.texcoord11(), i.texcoord12(), i.texcoord13(), float2(0.0, 0.0),
                       i.texcoord14().xy, i.texcoord14().zw);
    }
};

/// `_vertexanim_noise_directional`: the vertex noise takes TEXCOORD12's and 13's xy.
public struct ItemLayoutNoise : IItemLayout
{
    public static ItemUvs uvs(Interpolants i)
    {
        return itemUvs(i.texcoord10(), i.texcoord11(), float4(i.texcoord12().zw, i.texcoord13().zw), i.texcoord14(),
                       float2(0.0, 0.0), i.texcoord15().xy, i.texcoord15().zw);
    }
};

/// `_pivotmovement`: the pivot takes TEXCOORD10, and there is no opacity mask.
public struct ItemLayoutPivot : IItemLayout
{
    public static ItemUvs uvs(Interpolants i)
    {
        return itemUvs(i.texcoord11(), i.texcoord12(), i.texcoord13(), i.texcoord14(), float2(0.0, 0.0),
                       i.texcoord15().xy, i.texcoord15().zw);
    }
};

/// `_pbr_vertanim_vrig_*`: the rig takes TEXCOORD10.
public struct ItemLayoutVrig : IItemLayout
{
    public static ItemUvs uvs(Interpolants i)
    {
        return itemUvs(i.texcoord11(), i.texcoord12(), i.texcoord13(), i.texcoord14(), i.texcoord15().xy,
                       i.texcoord15().zw, i.texcoord16().xy);
    }
};

/// `_cloth`: as the standard, the opacity mask on the first UV set.
public struct ItemLayoutCloth : IItemLayout
{
    public static ItemUvs uvs(Interpolants i)
    {
        return itemUvs(i.texcoord10(), i.texcoord11(), i.texcoord12(), i.texcoord13(), i.texcoord8().xy,
                       i.texcoord14().xy, i.texcoord14().zw);
    }
};

/// `_subsurface`: the subsurface mask takes TEXCOORD11's xy and the translucency map
/// TEXCOORD15's, so each map after moves up.
public struct ItemLayoutSubsurface : IItemLayout
{
    public static ItemUvs uvs(Interpolants i)
    {
        return itemUvs(i.texcoord10(), float4(i.texcoord11().zw, i.texcoord12().xy),
                       float4(i.texcoord12().zw, i.texcoord13().xy), float4(i.texcoord13().zw, i.texcoord14().xy),
                       i.texcoord14().zw, i.texcoord15().zw, i.texcoord16().xy);
    }
};

/// `_subsurface`: the translucency map, kept above a floor, tints the hero
/// translucency colour where the subsurface mask is set.
public struct ItemTranslucency : IActorTranslucency
{
    public static float3 color(Interpolants i)
    {
        float strength = saturate(max(sampleMap(tex104, i.texcoord15().xy).x * mat(TranslucencyIntensity),
                                      mat(TranslucencyMinimumBrightness)));
        return mat(TranslucencyColorHero).xyz * strength;
    }
    public override static bool on(Interpolants i) { return sampleMap(tex145, i.texcoord11().xy).x > 0.5; }
};

/// What an item's alpha test compares.
public interface IItemOpacity
{
    static float alpha(float albedoAlpha, ItemUvs uv, Interpolants i);
}

public struct ItemOpacityAlbedo : IItemOpacity
{
    public static float alpha(float albedoAlpha, ItemUvs uv, Interpolants i) { return albedoAlpha; }
};

/// The opacity mask times the albedo's alpha.
public struct ItemOpacityMask : IItemOpacity
{
    public static float alpha(float albedoAlpha, ItemUvs uv, Interpolants i)
    {
        return sampleMap(tex87, uv.opacity).x * albedoAlpha;
    }
};

/// `_dithered`: the masked alpha against the frame's blue noise, scaled and offset.
public struct ItemOpacityDithered : IItemOpacity
{
    public static float alpha(float albedoAlpha, ItemUvs uv, Interpolants i)
    {
        float noise = blueNoiseAt(i.position().xy);
        float threshold = mat(NoiseOffset) + frac(scene::frameCount() * kGoldenRatio + noise) * mat(NoiseScale);
        return sampleMap(tex87, uv.opacity).x * albedoAlpha > threshold ? 1.0 : 0.0;
    }
};

/// The item's shading: its last touch to the albedo, and the hostile glow added to its
/// emission (each program has its own order).
public interface IItemShading
{
    static float3 albedo(float3 lit, float3 viewDir, float3 normal, float metal, Interpolants i);
    static float emission(float emission, float rim2);
}

public struct ItemShadingStandard : IItemShading
{
    public static float3 albedo(float3 lit, float3 viewDir, float3 normal, float metal, Interpolants i) { return lit; }
    public static float emission(float emission, float rim2) { return mat(PvPGlowIntensity) * rim2 * actor::pvpTint() + emission; }
};

/// `_cloth`: a fuzzy sheen toward the silhouette, brighter on bright albedo, where the
/// cloth mask and the metal leave it.
public struct ItemShadingCloth : IItemShading
{
    public static float3 albedo(float3 lit, float3 viewDir, float3 normal, float metal, Interpolants i)
    {
        float3 fuzzy = actor::clothFuzz(lit, viewDir, normal, mat(FuzzyShadingEffect), mat(FuzzyShadingPower));
        return lerp(fuzzy, lit, saturate((1.0 - sampleMap(tex108, i.texcoord8().xy).x) + metal));
    }
    public static float emission(float emission, float rim2) { return (actor::pvpTint() * rim2) * mat(PvPGlowIntensity) + emission; }
};

/// The hero surface without dyes, frost or the character fresnel: detail normals by
/// the dye mask's channel, blood, wetness, the hit flash and the highlight, and the
/// red tint and glow of a hostile player's item.
public struct ItemOpaque<L : IItemLayout, O : IItemOpacity, S : IItemShading> : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        ItemUvs uv = L.uvs(i);
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 objectPos = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);

        actor::DetailSets sets = actor::DetailSets(uv.mask, uv.detail1, uv.detail2, uv.detail3);

        // Normal: the base map, then each detail set's map laid over it (the hero's,
        // but for the third set's order).
        float3 n = sets.laid(unpackNormal(sampleMap(normal, uv.normal).xy));

        float3x3 tbn = i.tangentFrame();
        float3 viewNormal = mul(n, tbn);

        float3 viewDir = normalize(-viewPos);
        float3 viewVec = normalize(viewDir);
        float gDotV = dot(viewVec, normalize(geomNormal));

        float flash = actor::hitFlashFresnel(viewNormal, geomNormal, viewDir);

        // Emission: the mask (optionally sharpened), the fresnel-weighted map and the colour.
        float2 uvEm = mat(ZSwitchUVsetsEmissive) == UvSet.Second ? uv0.zw : uv0.xy;
        float emMask = sampleMap(tex86, uvEm).x;
        float emMap = actor::emissiveMap(uv.emissive, gDotV);
        float mask = actor::emissiveSharpen(emMask);
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = actor::emissiveColor(objectPos, uv.emissiveColor, D4_MATTEX_EMISSIVE);

        actor::Blood blood = actor::Blood(tex159, objectPos, mat(BloodinessBias), mat(BloodColor).w);
        float4 hitFlash = actor::hitFlash();
        actor::HitFlash hit = actor::HitFlash(flash, viewPos);
        float highlightFresnel = powExp2(1.0 - gDotV, hitFlash.y);
        float metalMap = sampleMap(metal, uv.metal).x;
        float metalness = metalMap - metalMap * blood.cover;
        float3 unitViewNormal = normalize(viewNormal);
        float glow = actor::rimGlow(unitViewNormal, actor::boundsHeight(objectPos));
        float4 overrideColor = actor::overrideColor();

        // Albedo: toward the emissive colour, then blood, the override colour on the rim,
        // the hit flash's tint and colour, and the highlight.
        float3 color = lerp(sampleMap(albedo, uv.albedo).xyz, emColor, emLerp);
        color = blood.albedo(color);
        color = lerp(color, overrideColor.xyz, overrideColor.w * glow);
        float emission = actor::itemEmission(mask + emMap, blood, glow, hit, highlightFresnel);
        float3 lit = hit.over(color) +
                     (actor::highlightColor() * highlightFresnel) * actor::highlightAlbedoWeight();

        // A hostile player's item: red toward the rim and with its glow.
        float rim = 1.0 - abs(gDotV);
        float rimSq = rim * rim;
        float pvp = saturate(rimSq + emission * mat(PvPEmissiveTintFactor)) * actor::pvpTint();

        float roughDetail = sets.roughness(sampleMap(roughness, uv0.xy).x);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Item);

        actor::Surface s;
        s.metal = boostedMetal(metalness);
        s.albedo = S.albedo(actor::pvpTinted(lit, pvp), viewDir, unitViewNormal, s.metal, i);
        s.roughness = blood.roughness(roughDetail) * wet.smoothing(metalness);
        s.ao = sampleMap(ao, uv.ao).x * mat(AOMultiplier);
        s.viewNormal = viewNormal;
        s.emission = S.emission(emission, rimSq);
        s.visible = fadeKept(i);
        s.alpha = O.alpha(sampleMap(albedo, uv.albedo).w, uv, i);
        return s;
    }
};
