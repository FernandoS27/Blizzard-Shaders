// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The items' VFX layer (`item_opaque_vfxLayer`): the item surface, its emissive colour
// replaced by the heroes' VFX layer (graphs/actor_hero_vfx.slang), which colours the albedo
// and lends the emission its noise.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// The item surface with the VFX layer: the layer's colour on the albedo by its colour lerp,
/// its emission over the emissive mask's by its emissive lerp (the two weights each in the
/// other's float order from the heroes'). The third set (TEXCOORD14) and the dye mask move
/// past TEXCOORD13.
public struct ItemVfxLayer : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 t = i.viewTangent();
        float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float4 uvBase = i.texcoord10(), uvAoNormal = i.texcoord11(), uvDetails = i.texcoord12(), uvDetails2 = i.texcoord14();

        // Which of three detail sets the dye mask's channel takes (CBAppearance 14..15).
        uint set = uint(d4DetailSetOfChannel(d4DyeChannel(d4Sample(tex54, uvDetails2.zw).x)));
        float d1 = set == 1u ? 1.0 : 0.0, d2 = set == 2u ? 1.0 : 0.0, d3 = set == 3u ? 1.0 : 0.0;

        // Normal: the base map, then each detail set's map laid over it.
        float2 n1 = d4Sample(tex212, uvDetails.xy).xy * 2.0 - 1.0;
        float2 n2 = d4Sample(tex213, uvDetails.zw).xy * 2.0 - 1.0;
        float2 n3 = d4Sample(tex214, uvDetails2.xy).xy * 2.0 - 1.0;
        float2 nb = d4Sample(normal, uvAoNormal.zw).xy * 2.0 - 1.0;
        float z1 = (sqrt(max(1.0 - n1.x * n1.x - n1.y * n1.y, 0.0)) - 1.0) * d1 + 1.0;
        float zb = sqrt(max(1.0 - nb.x * nb.x - nb.y * nb.y, 0.0));
        float z2 = (sqrt(max(1.0 - n2.x * n2.x - n2.y * n2.y, 0.0)) - 1.0) * d2 + 1.0;
        float k1 = d1 * mat(NormalIntensityDetailMap1);
        float3 a = float3(nb.x * z1 + k1 * n1.x * zb, nb.y * z1 + k1 * n1.y * zb, zb * z1);
        float ra = rsqrt(dot(a, a));
        float za = ra * a.z;
        float z3 = (sqrt(max(1.0 - n3.x * n3.x - n3.y * n3.y, 0.0)) - 1.0) * d3 + 1.0;
        float k2 = d2 * mat(NormalIntensityDetailMap2);
        float3 b = float3((a.x * z2) * ra + k2 * n2.x * za, (a.y * z2) * ra + k2 * n2.y * za, za * z2);
        float rb = rsqrt(dot(b, b));
        float zb2 = b.z * rb;
        float k3 = mat(NormalIntensityDetailMap3) * d3;
        float3 c = float3((rb * z3) * b.x + k3 * n3.x * zb2, (rb * z3) * b.y + k3 * n3.y * zb2, zb2 * z3);
        float3 n = c * rsqrt(dot(c, c));

        float3 bitangent = cross(g, t.xyz) * t.w;
        float3x3 tbn = float3x3(t.xyz, bitangent, g);
        float3 nv = mul(n, tbn);

        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float gDotV = dot(v, normalize(g));

        // The hit flash's fresnel, the mapped normal leaning the geometric one by the influence.
        float3 hn = float3(nv.z * g.x + nv.x * g.z, nv.z * g.y + nv.y * g.z, nv.z * g.z);
        float3 flashN = (normalize(hn) - g) * mat(HitFlashNormalMapInfluence) + g;
        float flash = saturate(exp2(log2(abs(dot(vd, flashN))) * mat(HitFlashFresnelPower)) * mat(HitFlashFresnelSlope));

        // The layer, its colour's and its emission's weights.
        HeroVfxLayerNode l = HeroVfxLayerNode.make(uv0, obj);
        float mask = l.mask;
        float lc = mat(ChrVfxLayerColorLerp), le = mat(ChrVfxLayerEmissiveLerp);
        float colorWeight = lc * (((mask - (mask * 2.0) * lc) + mad(lc, 2.0, -1.0) * (1.0 - mask)) + mask * 2.0);
        float emWeight = ((mask - (le * 2.0) * mask) + (1.0 - mask) * mad(le, 2.0, -1.0)) * le + (le * 2.0) * mask;

        // Emission: the mask (optionally sharpened), toward the layer's noise through its map.
        float2 uvEm = mat(ZSwitchUVsetsEmissive) == 1.0 ? uv0.zw : uv0.xy;
        float sharpen = min(mat(EmissiveSharpenMiddleValue), mat(EmissiveSharpenWidth));
        float emMask = d4Sample(tex86, uvEm).x;
        float sharpened = mat(UseSharpen) > 0.5 ? saturate(((sharpen - mat(EmissiveSharpenMiddleValue)) + emMask) / (sharpen * 2.0))
                                                : emMask;
        float maskEm = sharpened * mat(ChrVfxLayerEmissiveTextureMultiplier);
        float layerEm = (mat(ChrVfxLayerEmissiveMultiplier) * l.emNoise) * l.emissiveMap();

        float blood = d4ActorBlood(tex159, obj, mat(BloodinessBias), mat(BloodColor).w);
        float4 hf = d4HitFlash();
        float flashAmount = (hf.w * exp2(log2(saturate(d4HitFlashByMode(hf.z, flash))) * hf.y)) * hf.x;
        float flashBoosted = d4Wetness().x * (flashAmount * (d4HitFlashTintShape().z + 1.0) - flashAmount) + flashAmount;
        float tintWeight = exp2(log2(saturate(d4HitFlashByMode(d4HitFlashTintShape().y, flash))) * hf.y);
        float highlightFresnel = exp2(log2(1.0 - gDotV) * hf.y);
        float metalMap = d4Sample(metal, uvBase.xy).x;
        float metalness = metalMap - metalMap * blood;
        float3 nfin = normalize(nv);
        float glow = d4ActorRimGlow(nfin, d4BoundsHeight(obj));
        float proximity = d4HitProximity(p, mat(UseHitFlashProximityMask), mat(HitFlashProximityDistance));
        float4 over = d4ActorOverrideColor();

        // Albedo: toward the layer's colour, then blood, the override colour on the rim,
        // the hit flash's tint and colour, and the highlight.
        float3 color = lerp(d4Sample(albedo, uvBase.zw).xyz, l.color, colorWeight);
        color = lerp(color, mat(BloodColor).xyz, blood);
        color = lerp(color, over.xyz, over.w * glow);
        float flashMix = saturate(flashBoosted);
        float3 flashColor = mat(ColorHitflashEnabled) > 0.5 ? d4HitFlashColor() : float3(0.0, 0.0, 0.0);
        float3 tinted = saturate((d4HitFlashTint() - 1.0) * tintWeight + 1.0) * color;
        float emission = (((1.0 - clamp(blood, 0.0, 1.0) * 0.920000017) * lerp(maskEm, layerEm, emWeight) + glow) +
                          proximity * flashBoosted + d4LumaRec709(d4HighlightColor()) * highlightFresnel) /
                         d4Exposure(tex151, exposureSampler);
        float3 lit = ((((tinted - color) + (flashColor - tinted) * flashMix) * proximity) + color) +
                     (d4HighlightColor() * highlightFresnel) * d4HighlightAlbedoWeight();

        // A hostile player's item: red toward the rim and with its glow.
        float rim = 1.0 - abs(gDotV);
        float rim2 = rim * rim;
        float pvp = saturate(rim2 + emission * mat(PvPEmissiveTintFactor)) * d4PvpTint();

        float roughDetail = saturate((((d4Sample(tex218, uvDetails.xy).x * 2.0 - 1.0) * d1) * mat(RoughnessIntensityDetailMap1) +
                                      ((d4Sample(tex219, uvDetails.zw).x * 2.0 - 1.0) * d2) * mat(RoughnessIntensityDetailMap2)) +
                                     ((d4Sample(tex220, uvDetails2.xy).x * 2.0 - 1.0) * d3) * mat(RoughnessIntensityDetailMap3) +
                                     d4Sample(roughness, uv0.xy).x);
        float wet = saturate(d4ActorSurfaceState().x + mat(WetnessBias));

        D4ActorSurface s;
        s.metal = saturate(metalness * 1.20000005);
        s.albedo = lerp(lit, float3(0.5, 0.00999999978, 0.00999999978), pvp);
        s.roughness = lerp(roughDetail, 0.100000001, blood) * (wet * (metalness * 0.180000007 - 0.600000024) + 1.0);
        s.ao = d4Sample(ao, uvAoNormal.xy).x * mat(AOMultiplier);
        s.viewNormal = nv;
        s.emission = mat(PvPGlowIntensity) * rim2 * d4PvpTint() + emission;
        s.visible = i.color0().x >= d4DitherThreshold(i.position().xy);
        s.alpha = d4Sample(albedo, uvBase.zw).w;
        return s;
    }
};
