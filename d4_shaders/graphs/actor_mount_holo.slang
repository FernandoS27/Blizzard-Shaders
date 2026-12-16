// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `mount_opaque_pbr_holographic_ditherBlur`: the mount's surface under a holographic
// sheen. A fresnel of the base normal, leant toward the vertex normal and biased,
// reads a colour ramp by a noise, lays it over the albedo and scales its saturation,
// and lights the emissive mask.

implementing d4_shaders;
using namespace diablo4;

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
    public override static float4 baseUvs(Interpolants i) { return float4(i.texcoord12().xy, i.texcoord13().xy); }
    public override static float4 aoNormalUvs(Interpolants i) { return float4(i.texcoord12().zw, i.texcoord14().xy); }
    public override static float4 detailUvs(Interpolants i) { return float4(i.texcoord14().zw, i.texcoord15().xy); }
    public override static float4 detailUvs2(Interpolants i) { return float4(i.texcoord15().zw, i.texcoord16().xy); }
    public override static float4 emissiveUvs(Interpolants i) { return float4(i.texcoord16().zw, i.texcoord17().xy); }
};

namespace diablo4::actor
{
/// The view against the base normal (in view space) leant toward the vertex normal.
public float holoFacing(float3 viewDir, float3 baseNormal, float3 geomNormal)
{
    float3 leaned = (geomNormal - baseNormal) * mat(FresnelVertexNormalInfluence) + baseNormal;
    return dot(viewDir, normalize(leaned));
}

/// The holographic fresnel of @p facing: to a power, biased, by the strength.
public float holoFresnel(float facing)
{
    return (powExp2(1.0 - facing, mat(FresnelPower)) * (1.0 - mat(FresnelBias)) + mat(FresnelBias)) * mat(FresnelStrength);
}
} // namespace diablo4::actor

public struct MountHolographic<O : IMountOpacity, L : IHeroVariant> : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 objectPos = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float4 uvA = L.baseUvs(i), uvB = L.aoNormalUvs(i), uvC = L.detailUvs(i), uvD = L.detailUvs2(i);
        float4 uvE = L.emissiveUvs(i);
        float vertexMask = L.frostMask(i);

        actor::DetailSets sets = actor::DetailSets(uvD.zw, uvC.xy, uvC.zw, uvD.xy);

        // Normal: the base map, then each detail set's map laid over it.
        float2 baseXy = sampleMap(normal, uvB.zw).xy * 2.0 - 1.0;
        float baseZ = normalZ(baseXy);
        float3 n = sets.laidLastStepwise(float3(baseXy, baseZ));

        float3x3 tbn = i.tangentFrame();
        float3 viewNormal = mul(n, tbn);

        float ao = sampleMap(ao, uvB.xy).x;
        float3 viewDir = normalize(-viewPos);
        float3 viewVec = normalize(viewDir);
        float gDotV = dot(viewVec, normalize(geomNormal));
        float height = actor::boundsHeight(objectPos);

        // The sheen: the ramp by the fresnel and the noise, over the albedo, its saturation scaled.
        float holo = actor::holoFresnel(actor::holoFacing(viewVec, mul(float3(baseXy, baseZ), tbn), geomNormal));
        float shift = mat(GradientShiftStrength) * (holo + sampleMap(tex99, i.texcoord13().zw).x * mat(GradientNoiseStrength));
        float sheen = saturate(holo);
        float3 sheened = lerp(sampleMap(albedo, uvA.zw).xyz, sampleMap(tex89, float2(shift, shift)).xyz, sheen);
        float3 hsv = rgbToHsv(sheened);
        float3 albedoMap = hsvToRgb(float3(hsv.x, saturate(lerp(hsv.y, hsv.y * mat(ColorSaturationMultiplier), sheen)), hsv.z));

        // The dye: as the hero's.
        actor::Dye dye = actor::Dye(uv0.xy, sets.mask, albedoMap, sampleMap(roughness, uv0.xy).x);
        float metalness = mat(UsesDyeOpacityPackedTexture) > 0.5 ? L.packedMetal(dye.tex) : sampleMap(metal, uvA.xy).x;

        // Emission: the mask lit by the sheen, the fresnel-weighted map and the colour.
        float mask = mat(HolographicEmissiveMultiplier) * holo +
                     sampleMap(tex86, L.emissiveMaskUv(uv0, i)).x * mat(HolographicEmissiveTextureMultiplier);
        float emMap = actor::emissiveMap(uvE.xy, gDotV);
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = actor::emissiveColor(objectPos, uvE.zw, D4_MATTEX_EMISSIVE);

        // The override colour on the rim, before the vertex colour and the wetness.
        float glow = actor::rimGlow(normalize(viewNormal), height);
        float4 overrideColor = actor::overrideColor();
        float3 base = L.dye(albedoMap, dye);
        float3 color = lerp(base, emColor, emLerp);
        color = lerp(color, overrideColor.xyz, overrideColor.w * glow);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        color = actor::vertexColorTinted(color, i) * wet.darkening(metalness);

        // Frost: as the hero's, an ice tint and normal.
        actor::Frost frost = actor::Frost(actor::surfaceState().y * actor::frostCover(vertexMask, ao, objectPos, uv0.xy));
        float3 nFrost = frost.normal(n, objectPos);
        color = frost.albedo(color);
        float3 highlight = actor::highlight(gDotV);

        // Dead: darker over the darkening's duration, unless held off (row 59's x).
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::bloodiness());
        float roughDetail = sets.roughnessMount(dye.roughness);

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = frost.roughness(roughDetail * wet.smoothing(metalness));
        s.metal = frost.metal(metalness);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = mul(nFrost, tbn);
        s.emission = mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier) + glow) /
                     readExposure(tex151, exposureSampler);
        s.visible = fadeKept(i);
        s.alpha = O.alpha(sampleMap(albedo, uvA.zw).w, i);
        return s;
    }
};

/// `mount_hair_holographic`: the mount hair's maps but the emissive mask on 13's zw and
/// its colour map on 13's xy, the roughness on 14's xy; the NPCs' emissive tint.
public struct MountHairHolo : INpcHairLayout
{
    public static float2 normalUv(Interpolants i) { return i.texcoord12().xy; }
    public static float2 aoUv(Interpolants i) { return i.texcoord11().xy; }
    public static float2 emissiveMaskUv(Interpolants i) { return i.texcoord13().zw; }
    public static float2 emissiveUv(Interpolants i) { return i.texcoord13().xy; }
    public static float2 noiseUv(Interpolants i) { return i.texcoord11().zw; }
    public static float2 flowUv(Interpolants i) { return i.texcoord11().zw; }
    public static float roughnessMap(Interpolants i) { return sampleMap(roughness, i.texcoord14().xy).x; }
    public static float3 strand(float2 weights, float3 normal, float4 tangent, float3 bitangent, Interpolants i)
    {
        return weights.x * tangent.xyz + bitangent * weights.y;
    }
    public static float2 strandWeights(Interpolants i)
    {
        float noise = hairNoise(noiseUv(i));
        return float2(noise + 0.219520003, noise + 1.0);
    }
    public static float3 emissiveTint(float3 color, float emMask, Interpolants i)
    {
        return npcHairEmissiveTint(color, emMask, emissiveUv(i));
    }
};

/// The mount hair under the holographic sheen: the ramp laid over the strands' colour by
/// a noise and the fresnel (taken two-sided), its saturation scaled; the fresnel lights
/// the emissive mask.
public struct MountHairHolographic<L : INpcHairLayout> : actor::IHairGraph
{
    public static actor::Hair evaluate(Interpolants i)
    {
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 tangent = i.viewTangent();
        float4 objectPos = i.texcoord7();
        float2 uv0 = i.texcoord8().xy;

        float2 baseRaw = sampleMap(normal, L.normalUv(i)).xy * 2.0;
        float2 baseXy = baseRaw - 1.0;
        float baseZ = normalZ(baseXy);
        float3 bitangent = cross(geomNormal, tangent.xyz) * tangent.w;
        float3x3 tbn = float3x3(tangent.xyz, bitangent, geomNormal);
        float3 viewNormal = mul(float3(baseXy, baseZ), tbn);
        float3 viewDir = normalize(-viewPos);
        float3 viewVec = normalize(viewDir);
        float holo = actor::holoFresnel(abs(actor::holoFacing(viewVec, viewNormal, geomNormal)));
        float sheen = saturate(holo);

        float ao = sampleMap(ao, L.aoUv(i)).x;
        actor::Frost frost = actor::Frost(hairFrost(objectPos, uv0, ao, i.texcoord10().z));
        float glow = actor::rimGlow(normalize(viewNormal), actor::boundsHeight(objectPos));

        float gradient = sampleMap(tex96, uv0).x;
        float3 hair = lerp(npcHairColor(0u, mat(HairRootColor).xyz), npcHairColor(2u, mat(HairMidColor).xyz),
                           smoothCurve(saturate(gradient * 2.0)));
        hair = lerp(hair, npcHairColor(1u, mat(HairTipColor).xyz), smoothCurve(saturate((gradient - 0.5) * 2.0)));
        float4 albedoMap = sampleMap(albedo, uv0);
        float3 base = albedoMap.xyz * hair;
        float shift = mat(GradientShiftStrength) * holo;
        float3 sheened = ((sampleMap(tex89, float2(shift, shift)).xyz - base) * sampleMap(tex99, i.texcoord12().zw).x) * sheen + base;
        float3 hsv = rgbToHsv(sheened);
        float emMask = saturate(sampleMap(tex86, L.emissiveMaskUv(i)).x + mat(HolographicEmissiveMultiplier) * holo);
        float3 color = L.emissiveTint(hsvToRgb(float3(hsv.x, saturate(lerp(hsv.y, hsv.y * mat(ColorSaturationMultiplier), sheen)),
                                                        hsv.z)),
                                      emMask, i);
        float4 overrideColor = actor::overrideColor();
        color = lerp(color, overrideColor.xyz, overrideColor.w * glow);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        color = frost.albedo(wet.hairDarkened(color));
        // Held off by row 59's x, where the NPCs' surface reads its y.
        float death = actor::deathDarken(mat(DeathDarkenDuration), gActor[59].x);
        float3 highlight = actor::highlight(dot(viewVec, normalize(geomNormal)));

        actor::Hair o;
        o.surface.albedo = actor::darkenAndHighlight(color, death, highlight);
        o.surface.roughness = frost.roughness(wet.hairSmoothed(hairRoughness(L.roughnessMap(i))));
        o.surface.metal = 0.0;
        o.surface.ao = mat(AOMultiplier) * ao;
        o.surface.viewNormal = mul(frost.normalFromRaw(baseRaw, baseXy, baseZ, objectPos), tbn);
        o.surface.emission = mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul), L.emissive(emMask) + glow) /
                             readExposure(tex151, exposureSampler);
        o.surface.visible = true;
        o.surface.alpha = hairDither(L.coverage(albedoMap.w, i) * L.edge(abs(dot(viewDir, geomNormal))), i.position().xy);
        o.strand = L.strand(L.strandWeights(i), normalize(o.surface.viewNormal), tangent, bitangent, i);
        o.shading = hairShading(L.reflectance());
        o.shift = actor::hairShift();
        return o;
    }
};
