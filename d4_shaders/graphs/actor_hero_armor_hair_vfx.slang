// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `hero_armorHair_vfxLayer_dithered_vertAnim_noise_directional`: the heroes' armour hair
// (HeroArmorHair) under the heroes' VFX layer, its colour laid after the emissive tint,
// its emission lerped toward the layer's, its noises' alpha over the coverage under the
// shape.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// Which UV set the armour hair's albedo takes.
public interface IArmorHairVfxAlbedo
{
    static float2 uv(D4Interpolants i);
}

public struct ArmorHairVfxAlbedoUv0 : IArmorHairVfxAlbedo
{
    public static float2 uv(D4Interpolants i) { return i.texcoord8().xy; }
};

public struct ArmorHairVfxAlbedoUv1 : IArmorHairVfxAlbedo
{
    public static float2 uv(D4Interpolants i) { return i.texcoord9().xy; }
};

/// The normal on TEXCOORD13's xy, AO and the emissive colour in 16, the emissive mask and
/// dye mask in 17, the dye ramp and flow in 18, the noise in 12's xy; strands along the
/// tangent frame.
public struct HeroArmorHairVfx<V : IClipVolume, L : IArmorHairVfxAlbedo> : ID4ActorHairGraph
{
    public static D4ActorHair evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 t = i.viewTangent();
        float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);

        HeroVfxLayerNode l = HeroVfxLayerNode.make(uv0, obj);
        float2 nbRaw = d4Sample(normal, i.texcoord13().xy).xy * 2.0;
        float2 nb = nbRaw - 1.0;
        float zb = d4NormalZ(nb);
        float3 bitangent = cross(g, t.xyz) * t.w;
        float3x3 tbn = float3x3(t.xyz, bitangent, g);
        float3 nv = mul(float3(nb, zb), tbn);
        float3 vd = normalize(-p);
        float3 v = normalize(vd);

        float flash = d4HitFlashFresnel(nv, g, vd);
        D4ActorHitFlash hit = D4ActorHitFlash(flash, p);

        float blood = d4ActorBlood(tex161, obj, mat(BloodinessBias), mat(BloodColor).w);
        float glow = d4ActorRimGlow(normalize(nv), d4BoundsHeight(obj));

        // The dye: the channel's ramp of three colours along the dye texture's red.
        float4 albedoMap = d4Sample(albedo, L.uv(i));
        float3 color = albedoMap.xyz * albedoMap.xyz;
        float rough = hairRoughness(0.0);
        float ramp = d4Sample(tex56, i.texcoord18().xy).x;
        float dyeMask = d4Sample(tex54, i.texcoord17().zw).x;
        d4ApplyDye(dyeMask, ramp, color, rough);

        float emMask = d4Sample(tex86, i.texcoord17().xy).x;
        color = lerp(color, hairEmissiveColor(i.texcoord16().xy), mat(HairEmissiveColorLerp) * emMask);
        color = lerp(color, l.color, l.colorWeight);
        color = lerp(color, mat(BloodColor).xyz, blood);
        float4 over = d4ActorOverrideColor();
        color = lerp(color, over.xyz, over.w * glow);
        color = hit.over(color);
        float wet = d4ActorWetness();
        float ao = d4Sample(ao, i.texcoord16().zw).x;
        float frost = hairFrost(obj, uv0.xy, ao, i.texcoord11().z);
        color = d4HairWetFrosted(color, wet, frost);
        float3 highlight = d4ActorHighlight(dot(v, normalize(g)));
        float roughWet = d4WetHairRoughness(d4BloodiedRoughness(rough, blood), wet);

        // Emission: the hair's toward the layer's noise-weighted map.
        float hairEm = (((mat(HairEmissiveTextureMultiplier) * emMask) * mat(HairEmissiveMultiplier)) *
                        mat(ChrVfxLayerEmissiveTextureMultiplier));
        float layerEm = (mat(ChrVfxLayerEmissiveMultiplier) * l.emNoise) * l.emissiveMap();
        float emissive = d4BloodEmissionScale(blood) * ((layerEm - hairEm) * l.emWeight + hairEm);

        // Coverage: the albedo's alpha by the vertex colour's, toward the layer's noises
        // by the shape.
        float coverage = albedoMap.w * i.color0().x;
        float a1 = mat(Noise1AlphaMultiply) * l.noise1, a2 = mat(Noise2AlphaMultiply) * l.noise2;
        float white = max(mat(Noise1AlphaLerpToWhite) * (1.0 - a1) + a1, mat(Noise2AlphaLerpToWhite) * (1.0 - a2) + a2);
        float noise = saturate((white - 0.5) * (mat(AlphaContrast) + 1.0) + 0.5);
        float layer = (l.emNoise - noise) * mat(FresnelAlphaInfluence) + noise;

        D4ActorHair h;
        h.surface.albedo = d4Highlighted(color, highlight);
        h.surface.roughness = d4FrostedRoughness(roughWet, frost);
        h.surface.metal = 0.0;
        h.surface.ao = mat(AOMultiplier) * ao;
        h.surface.viewNormal = mul(d4FrostNormalFromRaw(nbRaw, nb, zb, frost, obj), tbn);
        h.surface.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                                 (emissive + glow) + hit.emission()) /
                             d4Exposure(tex151, exposureSampler);
        h.surface.visible = true;
        float a = V.apply((layer * coverage - coverage) * l.mask + coverage, i);
        h.surface.alpha = hairDither((a * saturate(abs(dot(vd, g)) * 10.0)) * mat(AlphaBrightnessGlobal), i.position().xy);
        float2 w = hairStrandWeights(i.texcoord12().xy, i.texcoord18().zw);
        h.strand = w.x * t.xyz + bitangent * w.y;
        h.shading = hairShading(hairReflectance());
        h.shift = d4HairShift();
        return h;
    }
};
