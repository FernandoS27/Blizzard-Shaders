// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `hero_armorHair_vfxLayer_dithered_vertAnim_noise_directional`: the heroes' armour hair
// (HeroArmorHair) under the heroes' VFX layer, its colour laid after the emissive tint,
// its emission lerped toward the layer's, its noises' alpha over the coverage under the
// shape.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

/// Which UV set the armour hair's albedo takes.
public interface IArmorHairVfxAlbedo
{
    static float2 uv(Interpolants i);
}

public struct ArmorHairVfxAlbedoUv0 : IArmorHairVfxAlbedo
{
    public static float2 uv(Interpolants i) { return i.texcoord8().xy; }
};

public struct ArmorHairVfxAlbedoUv1 : IArmorHairVfxAlbedo
{
    public static float2 uv(Interpolants i) { return i.texcoord9().xy; }
};

/// The normal on TEXCOORD13's xy, AO and the emissive colour in 16, the emissive mask and
/// dye mask in 17, the dye ramp and flow in 18, the noise in 12's xy; strands along the
/// tangent frame.
public struct HeroArmorHairVfx<V : IClipVolume, L : IArmorHairVfxAlbedo> : actor::IHairGraph
{
    public static actor::Hair evaluate(Interpolants i)
    {
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 tangent = i.viewTangent();
        float4 objectPos = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);

        HeroVfxLayerNode l = HeroVfxLayerNode.make(uv0, objectPos);
        float2 baseRaw = sampleMap(normal, i.texcoord13().xy).xy * 2.0;
        float2 baseXy = baseRaw - 1.0;
        float baseZ = normalZ(baseXy);
        float3 bitangent = cross(geomNormal, tangent.xyz) * tangent.w;
        float3x3 tbn = float3x3(tangent.xyz, bitangent, geomNormal);
        float3 viewNormal = mul(float3(baseXy, baseZ), tbn);
        float3 viewDir = normalize(-viewPos);
        float3 viewVec = normalize(viewDir);

        float flash = actor::hitFlashFresnel(viewNormal, geomNormal, viewDir);
        actor::HitFlash hit = actor::HitFlash(flash, viewPos);

        actor::Blood blood = actor::Blood(tex161, objectPos, mat(BloodinessBias), mat(BloodColor).w);
        float glow = actor::rimGlow(normalize(viewNormal), actor::boundsHeight(objectPos));

        // The dye: the channel's ramp of three colours along the dye texture's red.
        float4 albedoMap = sampleMap(albedo, L.uv(i));
        float3 color = albedoMap.xyz * albedoMap.xyz;
        float rough = hairRoughness(0.0);
        float ramp = sampleMap(tex56, i.texcoord18().xy).x;
        float dyeMask = sampleMap(tex54, i.texcoord17().zw).x;
        actor::applyDye(dyeMask, ramp, color, rough);

        float emMask = sampleMap(tex86, i.texcoord17().xy).x;
        color = lerp(color, hairEmissiveColor(i.texcoord16().xy), mat(HairEmissiveColorLerp) * emMask);
        color = lerp(color, l.color, l.colorWeight);
        color = blood.albedo(color);
        float4 over = actor::overrideColor();
        color = lerp(color, over.xyz, over.w * glow);
        color = hit.over(color);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        float ao = sampleMap(ao, i.texcoord16().zw).x;
        actor::Frost frost = actor::Frost(hairFrost(objectPos, uv0.xy, ao, i.texcoord11().z));
        color = frost.albedo(wet.hairDarkened(color));
        float3 highlight = actor::highlight(dot(viewVec, normalize(geomNormal)));
        float roughWet = wet.hairSmoothed(blood.roughness(rough));

        // Emission: the hair's toward the layer's noise-weighted map.
        float hairEm = (((mat(HairEmissiveTextureMultiplier) * emMask) * mat(HairEmissiveMultiplier)) *
                        mat(ChrVfxLayerEmissiveTextureMultiplier));
        float layerEm = (mat(ChrVfxLayerEmissiveMultiplier) * l.emNoise) * l.emissiveMap();
        float emissive = blood.emissionScale() * ((layerEm - hairEm) * l.emWeight + hairEm);

        // Coverage: the albedo's alpha by the vertex colour's, toward the layer's noises
        // by the shape.
        float coverage = albedoMap.w * i.color0().x;
        float a1 = mat(Noise1AlphaMultiply) * l.noise1, a2 = mat(Noise2AlphaMultiply) * l.noise2;
        float white = max(mat(Noise1AlphaLerpToWhite) * (1.0 - a1) + a1, mat(Noise2AlphaLerpToWhite) * (1.0 - a2) + a2);
        float noise = saturate((white - 0.5) * (mat(AlphaContrast) + 1.0) + 0.5);
        float layer = (l.emNoise - noise) * mat(FresnelAlphaInfluence) + noise;

        actor::Hair h;
        h.surface.albedo = actor::highlighted(color, highlight);
        h.surface.roughness = frost.roughness(roughWet);
        h.surface.metal = 0.0;
        h.surface.ao = mat(AOMultiplier) * ao;
        h.surface.viewNormal = mul(frost.normalFromRaw(baseRaw, baseXy, baseZ, objectPos), tbn);
        h.surface.emission = mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                                 (emissive + glow) + hit.emission()) /
                             readExposure(tex151, exposureSampler);
        h.surface.visible = true;
        float a = V.apply((layer * coverage - coverage) * l.mask + coverage, i);
        h.surface.alpha = hairDither((a * saturate(abs(dot(viewDir, geomNormal)) * 10.0)) * mat(AlphaBrightnessGlobal), i.position().xy);
        float2 w = hairStrandWeights(i.texcoord12().xy, i.texcoord18().zw);
        h.strand = w.x * tangent.xyz + bitangent * w.y;
        h.shading = hairShading(hairReflectance());
        h.shift = actor::hairShift();
        return h;
    }
};
