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

        // The dye: the channel's ramp of three colours along the dye texture's red.
        float4 albedoMap = d4Sample(albedo, L.uv(i));
        float3 color = albedoMap.xyz * albedoMap.xyz;
        float rough = hairRoughness(0.0);
        float ramp = d4Sample(tex56, i.texcoord18().xy).x;
        float dyeMask = d4Sample(tex54, i.texcoord17().zw).x;
        uint channel = (dyeMask <= 0.0 || !d4DyesOn()) ? 0u : (uint(dyeMask * 255.0) >> 5) + 1u;
        if (channel != 0u)
        {
            uint dye = channel - 1u;
            uint row = dye * 3u;
            float t2 = ramp * 2.0;
            if (ramp > 0.5)
                color = lerp(d4DyeRamp(row + 1u).xyz, d4DyeRamp(row + 2u).xyz, t2 - 1.0);
            else
                color = lerp(d4DyeRamp(row).xyz, d4DyeRamp(row + 1u).xyz, t2);
            rough = saturate(d4DyeRoughness(dye) + rough);
        }

        float emMask = d4Sample(tex86, i.texcoord17().xy).x;
        color = lerp(color, hairEmissiveColor(i.texcoord16().xy), mat(HairEmissiveColorLerp) * emMask);
        color = lerp(color, l.color, l.colorWeight);
        color = lerp(color, mat(BloodColor).xyz, blood);
        float4 over = d4ActorOverrideColor();
        color = lerp(color, over.xyz, over.w * glow);
        float flashMix = saturate(flashBoosted);
        float3 flashColor = mat(ColorHitflashEnabled) > 0.5 ? d4HitFlashColor() : float3(0.0, 0.0, 0.0);
        float3 tinted = saturate((d4HitFlashTint() - 1.0) * tintWeight + 1.0) * color;
        float proximity = d4HitProximity(p, mat(UseHitFlashProximityMask), mat(HitFlashProximityDistance));
        color = proximity * ((tinted - color) + (flashColor - tinted) * flashMix) + color;
        float wet = saturate(d4ActorSurfaceState().x + mat(WetnessBias));
        float ao = d4Sample(ao, i.texcoord16().zw).x;
        float frost = hairFrost(obj, uv0.xy, ao, i.texcoord11().z);
        color = lerp((1.0 - wet * 0.649999976) * color, float3(0.267358005, 0.363604009, 0.388909996), frost);
        float3 highlight = d4HighlightColor() * exp2(log2(1.0 - dot(v, normalize(g))) * mat(ChrHighlightFresnelPower));
        float roughWet = lerp(rough, 0.100000001, blood) * (1.0 - wet * 0.600000024);

        // Emission: the hair's toward the layer's noise-weighted map.
        float hairEm = (((mat(HairEmissiveTextureMultiplier) * emMask) * mat(HairEmissiveMultiplier)) *
                        mat(ChrVfxLayerEmissiveTextureMultiplier));
        float layerEm = (mat(ChrVfxLayerEmissiveMultiplier) * l.emNoise) * l.emissiveMap();
        float emissive = (1.0 - clamp(blood, 0.0, 1.0) * 0.920000017) * ((layerEm - hairEm) * l.emWeight + hairEm);

        // Coverage: the albedo's alpha by the vertex colour's, toward the layer's noises
        // by the shape.
        float coverage = albedoMap.w * i.color0().x;
        float a1 = mat(Noise1AlphaMultiply) * l.noise1, a2 = mat(Noise2AlphaMultiply) * l.noise2;
        float white = max(mat(Noise1AlphaLerpToWhite) * (1.0 - a1) + a1, mat(Noise2AlphaLerpToWhite) * (1.0 - a2) + a2);
        float noise = saturate((white - 0.5) * (mat(AlphaContrast) + 1.0) + 0.5);
        float layer = (l.emNoise - noise) * mat(FresnelAlphaInfluence) + noise;

        D4ActorHair h;
        h.surface.albedo = mad(0.25, highlight, color);
        h.surface.roughness = lerp(roughWet, 0.800000012, frost);
        h.surface.metal = 0.0;
        h.surface.ao = mat(AOMultiplier) * ao;
        h.surface.viewNormal = mul(hairFrostBend(nbRaw, nb, zb, obj, frost), tbn);
        h.surface.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                                 (emissive + glow) + proximity * flashBoosted) /
                             d4Exposure(tex151, exposureSampler);
        h.surface.visible = true;
        float a = V.apply((layer * coverage - coverage) * l.mask + coverage, i);
        h.surface.alpha = hairDither((a * saturate(abs(dot(vd, g)) * 10.0)) * mat(AlphaBrightnessGlobal), i.position().xy);
        float2 w = hairStrandWeights(i.texcoord12().xy, i.texcoord18().zw);
        h.strand = w.x * t.xyz + bitangent * w.y;
        h.shading = hairShading(hairReflectance());
        h.shift = mat(HairHighlightShift) * 0.104719996;
        return h;
    }
};
