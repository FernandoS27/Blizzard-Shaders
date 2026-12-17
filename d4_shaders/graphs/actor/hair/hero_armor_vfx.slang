// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `hero_armorHair_vfxLayer_dithered_vertAnim_noise_directional`: the heroes' armour hair
// (HeroArmorHair) under the heroes' VFX layer, its colour laid after the emissive tint,
// its emission lerped toward the layer's, its noises' alpha over the coverage under the
// shape.

#include "prelude.slangh"

/// Which UV set the armour hair's albedo takes.
public interface IArmorHairVfxAlbedo
{
    static float2 uv(Interpolants i);
}

public struct ArmorHairVfxAlbedoUv0 : IArmorHairVfxAlbedo
{
    public static float2 uv(Interpolants i) { return actor::PixelLayout.uv0(i).xy; }
};

public struct ArmorHairVfxAlbedoUv1 : IArmorHairVfxAlbedo
{
    public static float2 uv(Interpolants i) { return actor::PixelLayout.uv0(i).zw; }
};

struct HeroArmorHairVfxUvs
{
    float vertexMask;
    float2 noise, normal, emissiveColor, ao, emissiveMask, dyeMask, dyeRamp, flow;
    [ForceInline] __init(Interpolants i)
    {
        vertexMask = i.texcoord11().z;
        noise = i.texcoord12().xy;
        normal = i.texcoord13().xy;
        split(i.texcoord16(), emissiveColor, ao);
        split(i.texcoord17(), emissiveMask, dyeMask);
        split(i.texcoord18(), dyeRamp, flow);
    }
};

/// The normal on TEXCOORD13's xy, AO and the emissive colour in 16, the emissive mask and
/// dye mask in 17, the dye ramp and flow in 18, the noise in 12's xy; strands along the
/// tangent frame.
public struct HeroArmorHairVfx<V : IClipVolume, L : IArmorHairVfxAlbedo> : actor::IHairGraph
{
    public static actor::Hair evaluate(Interpolants i)
    {
        HeroArmorHairVfxUvs uv = HeroArmorHairVfxUvs(i);
        actor::Pixel px = actor::Pixel(i);
        float4 tangent = i.viewTangent();

        HeroVfxLayerNode l = HeroVfxLayerNode.make(px.uv0, px.objectPos);
        float2 baseRaw = sampleMap(normal, uv.normal).xy * 2.0;
        float2 baseXy = baseRaw - 1.0;
        float baseZ = normalZ(baseXy);
        float3 bitangent = cross(px.geomNormal, tangent.xyz) * tangent.w;
        float3x3 tbn = float3x3(tangent.xyz, bitangent, px.geomNormal);
        float3 viewNormal = mul(float3(baseXy, baseZ), tbn);

        actor::HitFlash hit = px.hit(viewNormal);

        actor::Blood blood = actor::Blood(actor::hairBloodMap, px.objectPos, mat(BloodinessBias), mat(BloodColor).w);
        actor::Rim rim = actor::Rim(px.glow(viewNormal));

        // The dye: the channel's ramp of three colours along the dye texture's red.
        float4 albedoMap = sampleMap(albedo, L.uv(i));
        float3 color = albedoMap.xyz * albedoMap.xyz;
        float rough = hairRoughness(0.0);
        float ramp = sampleMap(dyeRampMap, uv.dyeRamp).x;
        float dyeMask = sampleMap(dyeMaskMap, uv.dyeMask).x;
        actor::applyDye(dyeMask, ramp, color, rough);

        float emMask = sampleMap(emissiveMaskMap, uv.emissiveMask).x;
        color = lerp(color, hairEmissiveColor(uv.emissiveColor), mat(HairEmissiveColorLerp) * emMask);
        color = lerp(color, l.color, l.colorWeight);
        color = blood.albedo(color);
        color = rim.over(color);
        color = hit.over(color);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        float ao = sampleMap(ao, uv.ao).x;
        actor::Frost frost = actor::Frost(hairFrost(px.objectPos, px.uv0.xy, ao, uv.vertexMask));
        color = frost.albedo(wet.hairDarkened(color));
        float3 highlight = actor::highlight(dot(px.viewVec, normalize(px.geomNormal)));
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
        h.surface.viewNormal = mul(frost.normalFromRaw(baseRaw, baseXy, baseZ, px.objectPos), tbn);
        h.surface.emission = actor::emitted(highlight, (emissive + rim.glow) + hit.emission());
        h.surface.visible = true;
        float a = V.apply((layer * coverage - coverage) * l.mask + coverage, i);
        h.surface.alpha = hairDither((a * saturate(abs(dot(px.viewDir, px.geomNormal)) * kHairEdgeSharpness)) *
                                     mat(AlphaBrightnessGlobal), i.position().xy);
        float2 w = hairStrandWeights(uv.noise, uv.flow);
        h.strand = w.x * tangent.xyz + bitangent * w.y;
        h.shading = hairShading(hairReflectance());
        h.shift = actor::hairShift();
        return h;
    }
};
