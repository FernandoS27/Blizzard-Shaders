// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `mount_opaque_pbr_holographic_ditherBlur`: the mount's surface under a holographic
// sheen. A fresnel of the base normal, leant toward the vertex normal and biased,
// reads a colour ramp by a noise, lays it over the albedo and scales its saturation,
// and lights the emissive mask.

implementing d4_shaders;

#define mat(name) D4_MAT_##name
// The CBMatTex row of the emissive colour map's transform (the translator's, as read).
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// Metal and AO on 12, albedo and the gradient noise on 13, the normal and the first
/// detail set on 14, the other two on 15, the dye mask and the emissive map on 16 and
/// the emissive colour map on 17's xy.
public struct MountHoloLayout : IHeroVariant
{
    public override static float4 baseUvs(D4Interpolants i) { return float4(i.texcoord12().xy, i.texcoord13().xy); }
    public override static float4 aoNormalUvs(D4Interpolants i) { return float4(i.texcoord12().zw, i.texcoord14().xy); }
    public override static float4 detailUvs(D4Interpolants i) { return float4(i.texcoord14().zw, i.texcoord15().xy); }
    public override static float4 detailUvs2(D4Interpolants i) { return float4(i.texcoord15().zw, i.texcoord16().xy); }
    public override static float4 emissiveUvs(D4Interpolants i) { return float4(i.texcoord16().zw, i.texcoord17().xy); }
};

/// The view against the base normal (in view space) leant toward the vertex normal.
public float d4HoloFacing(float3 viewDir, float3 baseNormal, float3 geomNormal)
{
    float3 leaned = (geomNormal - baseNormal) * mat(FresnelVertexNormalInfluence) + baseNormal;
    return dot(viewDir, normalize(leaned));
}

/// The holographic fresnel of @p facing: to a power, biased, by the strength.
public float d4HoloFresnel(float facing)
{
    return (d4Pow(1.0 - facing, mat(FresnelPower)) * (1.0 - mat(FresnelBias)) + mat(FresnelBias)) * mat(FresnelStrength);
}

public struct MountHolographic<O : IMountOpacity, L : IHeroVariant> : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float4 uvA = L.baseUvs(i), uvB = L.aoNormalUvs(i), uvC = L.detailUvs(i), uvD = L.detailUvs2(i);
        float4 uvE = L.emissiveUvs(i);
        float vertexMask = L.frostMask(i);

        D4DetailSets sets = D4DetailSets(uvD.zw, uvC.xy, uvC.zw, uvD.xy);

        // Normal: the base map, then each detail set's map laid over it.
        float2 baseXy = d4Sample(normal, uvB.zw).xy * 2.0 - 1.0;
        float baseZ = d4NormalZ(baseXy);
        float3 n = sets.laidLastStepwise(float3(baseXy, baseZ));

        float3x3 tbn = i.tangentFrame();
        float3 nv = mul(n, tbn);

        float ao = d4Sample(ao, uvB.xy).x;
        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float gDotV = dot(v, normalize(g));
        float height = d4BoundsHeight(obj);

        // The sheen: the ramp by the fresnel and the noise, over the albedo, its saturation scaled.
        float holo = d4HoloFresnel(d4HoloFacing(v, mul(float3(baseXy, baseZ), tbn), g));
        float shift = mat(GradientShiftStrength) * (holo + d4Sample(tex99, i.texcoord13().zw).x * mat(GradientNoiseStrength));
        float sheen = saturate(holo);
        float3 sheened = lerp(d4Sample(albedo, uvA.zw).xyz, d4Sample(tex89, float2(shift, shift)).xyz, sheen);
        float3 hsv = d4RgbToHsv(sheened);
        float3 albedoMap = d4HsvToRgb(float3(hsv.x, saturate(lerp(hsv.y, hsv.y * mat(ColorSaturationMultiplier), sheen)), hsv.z));

        // The dye: as the hero's.
        D4Dye dye = D4Dye(uv0.xy, sets.mask, albedoMap, d4Sample(roughness, uv0.xy).x);
        float metalness = mat(UsesDyeOpacityPackedTexture) > 0.5 ? L.packedMetal(dye.tex) : d4Sample(metal, uvA.xy).x;

        // Emission: the mask lit by the sheen, the fresnel-weighted map and the colour.
        float mask = mat(HolographicEmissiveMultiplier) * holo +
                     d4Sample(tex86, L.emissiveMaskUv(uv0, i)).x * mat(HolographicEmissiveTextureMultiplier);
        float emMap = d4ActorEmissiveMap(uvE.xy, gDotV);
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = d4ActorEmissiveColor(obj, uvE.zw, D4_MATTEX_EMISSIVE);

        // The override colour on the rim, before the vertex colour and the wetness.
        float glow = d4ActorRimGlow(normalize(nv), height);
        float4 overrideColor = d4ActorOverrideColor();
        float3 base = L.dye(albedoMap, dye);
        float3 color = lerp(base, emColor, emLerp);
        color = lerp(color, overrideColor.xyz, overrideColor.w * glow);
        float wet = d4ActorWetness();
        color = d4VertexColorTinted(color, i) * d4WetDarken(metalness, wet);

        // Frost: as the hero's, an ice tint and normal.
        float frost = d4ActorSurfaceState().y * d4FrostCover(vertexMask, ao, obj, uv0.xy);
        float3 nFrost = d4FrostNormal(n, frost, obj);
        color = d4Frosted(color, frost);
        float3 highlight = d4ActorHighlight(gDotV);

        // Dead: darker over the darkening's duration, unless held off (row 59's x).
        float death = d4DeathDarken(mat(DeathDarkenDuration), d4Bloodiness());
        float roughDetail = sets.roughnessMount(dye.roughness);

        D4ActorSurface s;
        s.albedo = d4DarkenAndHighlight(color, death, highlight);
        s.roughness = d4FrostedRoughness(roughDetail * d4WetRoughness(metalness, wet), frost);
        s.metal = d4FrostedMetal(metalness, frost);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = mul(nFrost, tbn);
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier) + glow) /
                     d4Exposure(tex151, exposureSampler);
        s.visible = d4FadeKept(i);
        s.alpha = O.alpha(d4Sample(albedo, uvA.zw).w, i);
        return s;
    }
};

/// `mount_hair_holographic`: the mount hair's maps but the emissive mask on 13's zw and
/// its colour map on 13's xy, the roughness on 14's xy; the NPCs' emissive tint.
public struct MountHairHolo : INpcHairLayout
{
    public static float2 normalUv(D4Interpolants i) { return i.texcoord12().xy; }
    public static float2 aoUv(D4Interpolants i) { return i.texcoord11().xy; }
    public static float2 emissiveMaskUv(D4Interpolants i) { return i.texcoord13().zw; }
    public static float2 emissiveUv(D4Interpolants i) { return i.texcoord13().xy; }
    public static float2 noiseUv(D4Interpolants i) { return i.texcoord11().zw; }
    public static float2 flowUv(D4Interpolants i) { return i.texcoord11().zw; }
    public static float roughnessMap(D4Interpolants i) { return d4Sample(roughness, i.texcoord14().xy).x; }
    public static float3 strand(float2 weights, float3 normal, float4 tangent, float3 bitangent, D4Interpolants i)
    {
        return weights.x * tangent.xyz + bitangent * weights.y;
    }
    public static float2 strandWeights(D4Interpolants i)
    {
        float noise = hairNoise(noiseUv(i));
        return float2(noise + 0.219520003, noise + 1.0);
    }
    public static float3 emissiveTint(float3 color, float emMask, D4Interpolants i)
    {
        return npcHairEmissiveTint(color, emMask, emissiveUv(i));
    }
};

/// The mount hair under the holographic sheen: the ramp laid over the strands' colour by
/// a noise and the fresnel (taken two-sided), its saturation scaled; the fresnel lights
/// the emissive mask.
public struct MountHairHolographic<L : INpcHairLayout> : ID4ActorHairGraph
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
        float holo = d4HoloFresnel(abs(d4HoloFacing(v, nv, g)));
        float sheen = saturate(holo);

        float ao = d4Sample(ao, L.aoUv(i)).x;
        float frost = hairFrost(obj, uv0, ao, i.texcoord10().z);
        float glow = d4ActorRimGlow(normalize(nv), d4BoundsHeight(obj));

        float gradient = d4Sample(tex96, uv0).x;
        float3 hair = lerp(npcHairColor(0u, mat(HairRootColor).xyz), npcHairColor(2u, mat(HairMidColor).xyz),
                           d4SmoothCurve(saturate(gradient * 2.0)));
        hair = lerp(hair, npcHairColor(1u, mat(HairTipColor).xyz), d4SmoothCurve(saturate((gradient - 0.5) * 2.0)));
        float4 albedoMap = d4Sample(albedo, uv0);
        float3 base = albedoMap.xyz * hair;
        float shift = mat(GradientShiftStrength) * holo;
        float3 sheened = ((d4Sample(tex89, float2(shift, shift)).xyz - base) * d4Sample(tex99, i.texcoord12().zw).x) * sheen + base;
        float3 hsv = d4RgbToHsv(sheened);
        float emMask = saturate(d4Sample(tex86, L.emissiveMaskUv(i)).x + mat(HolographicEmissiveMultiplier) * holo);
        float3 color = L.emissiveTint(d4HsvToRgb(float3(hsv.x, saturate(lerp(hsv.y, hsv.y * mat(ColorSaturationMultiplier), sheen)),
                                                        hsv.z)),
                                      emMask, i);
        float4 overrideColor = d4ActorOverrideColor();
        color = lerp(color, overrideColor.xyz, overrideColor.w * glow);
        float wet = d4ActorWetness();
        color = d4HairWetFrosted(color, wet, frost);
        // Held off by row 59's x, where the NPCs' surface reads its y.
        float death = d4DeathDarken(mat(DeathDarkenDuration), gActor[59].x);
        float3 highlight = d4ActorHighlight(dot(v, normalize(g)));

        D4ActorHair o;
        o.surface.albedo = d4DarkenAndHighlight(color, death, highlight);
        o.surface.roughness = d4FrostedRoughness(d4WetHairRoughness(hairRoughness(L.roughnessMap(i)), wet), frost);
        o.surface.metal = 0.0;
        o.surface.ao = mat(AOMultiplier) * ao;
        o.surface.viewNormal = mul(d4FrostNormalFromRaw(baseRaw, baseXy, baseZ, frost, obj), tbn);
        o.surface.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul), L.emissive(emMask) + glow) /
                             d4Exposure(tex151, exposureSampler);
        o.surface.visible = true;
        o.surface.alpha = hairDither(L.coverage(albedoMap.w, i) * L.edge(abs(dot(vd, g))), i.position().xy);
        o.strand = L.strand(L.strandWeights(i), normalize(o.surface.viewNormal), t, bitangent, i);
        o.shading = hairShading(L.reflectance());
        o.shift = d4HairShift();
        return o;
    }
};
