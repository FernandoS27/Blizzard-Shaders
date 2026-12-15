// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `boss_seahagDeathSkin_opaque_skin_dissolveWipe`: the sea hag's dead skin. A distorted
// noise (two scrolls of one map, times a mask) blends a second, noisy surface over the
// skin: its normals, colour, metal, roughness and emission. Its UVs are a UV set or a
// cylinder around the bounds along an axis of the material's choice. The skin glows
// toward a colour on its emissive mask and darkens away from a fresnel rim; frost
// spares the subsurface. A wipe map with a floor cuts the alpha.

implementing d4_shaders;

#define mat(name) D4_MAT_##name
// The CBMatTex row of the distortion map's transform (the translator's, as read).
#ifndef D4_MATTEX_SEAHAG_DISTORTION
#define D4_MATTEX_SEAHAG_DISTORTION 0
#endif

/// The angle around the bounds' axis and the height along it, with the axes turned so
/// that @p axis's (0 z, 1 x, 2 y) is the cylinder's.
float2 seahagCylinder(float4 obj, float axis, bool invert)
{
    float3 q = axis == 1.0 ? obj.zxy : (axis == 2.0 ? obj.yzx : obj.xyz);
    float3 mx = axis == 1.0 ? d4BoundsMax().zxy : (axis == 2.0 ? d4BoundsMax().yzx : d4BoundsMax().xyz);
    float3 mn = axis == 1.0 ? d4BoundsMin().zxy : (axis == 2.0 ? d4BoundsMin().yzx : d4BoundsMin().xyz);
    float3 u = ((invert ? -q : q) - mn) / (mx - mn);
    return float2(atan2(u.y * 2.0 - 1.0, u.x * 2.0 - 1.0) * 0.159154937 + 0.5, 1.0 - u.z);
}

/// The translucency in TEXCOORD14's xy, the subsurface mask in 17's zw.
public struct SeahagLayout : IMonsterLayout
{
    public static MonsterUvs uvs(D4Interpolants i)
    {
        MonsterUvs u = (MonsterUvs)0;
        u.translucency = i.texcoord14().xy;
        u.subsurface = i.texcoord17().zw;
        return u;
    }
};

public struct BossSeahagDeathSkin : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 t = i.viewTangent();
        float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float2 uvLayer = i.texcoord15().xy;
        float vertexMask = i.texcoord11().z;

        // The noise layer's UVs: a UV set or the bounds' cylinder, pushed by the distortion.
        float type = mat(ChrNoiseUVType);
        float2 uvD = type == 0.0 ? uv0.xy
                   : type == 2.0 ? uv0.zw
                   : type == 1.0 ? float2(d4BoundsAngle(obj), 1.0 - d4BoundsAt(obj, 2)) : uv0.xy;
        float2 d = d4SampleWith(tex105, dissolveNoiseSampler, d4MatTexTransform(D4_MATTEX_SEAHAG_DISTORTION, uvD)).xy * 2.0 - 1.0;
        float2 cylinder = seahagCylinder(obj, mat(CylindricalUVProjectionDirection), mat(InvertCylindricalUVs) > 0.5);
        float2 dist = float2(mat(UVDistortion1UStrength) * d.x, mat(UVDistortion1VStrength) * d.y) *
                      mat(UVDistortionGlobalStrength);
        float2 uvN = type == 0.0 ? i.texcoord16().xy
                   : type == 2.0 ? i.texcoord16().zw
                   : type == 1.0 ? cylinder : float2(0.0, 0.0);
        float noise = ((d4SampleWith(tex97, dissolveNoiseSampler, uvN + dist).x * mat(NoiseMultiplyContrastFactor)) *
                       d4SampleWith(tex97, dissolveNoiseSampler, dist + uvLayer).x) *
                      d4Sample(tex93, i.texcoord18().zw).x;

        // Normal: the layer's two normals blended, over the skin's map where the noise is.
        float2 na = d4Sample(tex52, uvLayer).xy * 2.0 - 1.0;
        float za = sqrt(max(1.0 - na.x * na.x - na.y * na.y, 0.0));
        float2 nb = d4Sample(tex52, uvN).xy * 2.0 - 1.0;
        float zb = sqrt(max(1.0 - nb.x * nb.x - nb.y * nb.y, 0.0));
        float3 nl = normalize(float3(nb.x * za + zb * na.x, nb.y * za + zb * na.y, zb * za));
        float2 nm = d4Sample(normal, i.texcoord13().zw).xy * 2.0 - 1.0;
        float zm = sqrt(max(1.0 - nm.x * nm.x - nm.y * nm.y, 0.0));
        float3 skinN = float3(nm, zm);
        float3 n = lerp(skinN, normalize(float3(nm.x * nl.z + nl.x * zm, nm.y * nl.z + nl.y * zm, zm * nl.z)), noise);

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

        // The rim: the fresnel off the skin's own normal, inverted where the material says.
        float rim = d4ActorFresnel(dot(v, normalize(mul(skinN, tbn))), mat(FresnelDoubleSided), mat(FresnelPower),
                                   mat(FresnelSlope));
        rim = saturate(ceil(mat(FresnelInverse))) * (rim * -2.0 + 1.0) + rim;

        // Albedo: the skin away from the rim and its dark parts fades to its translucency
        // map's tint, glows toward the colour on the emissive mask, then the layer's noisy
        // colour where the noise is.
        float3 tint = d4Sample(tex104, i.texcoord14().xy).xyz;
        float lit = saturate(saturate(1.0 - d4LumaRec709(tint) * 60.0) + rim);
        float4 albedoMap = d4Sample(albedo, i.texcoord13().xy);
        float glowMask = mat(EmissiveMultiplier) * d4Sample(tex86, i.texcoord18().xy).x;
        float3 color = lerp(tint * 0.0500000007, albedoMap.xyz, lit);
        color = lerp(color, mat(ColorGlowColor).xyz, saturate(glowMask));
        float3 noiseColor = d4Sample(tex43, uvLayer).xyz * mat(ColorNoiseMultiplier) * d4Sample(tex45, uvN).xyz;
        color = lerp(color, noiseColor, noise);

        float4 hf = d4HitFlash();
        float flashAmount = (hf.w * exp2(log2(saturate(d4HitFlashByMode(hf.z, flash))) * hf.y)) * hf.x;
        float flashBoosted = d4Wetness().x * (flashAmount * (d4HitFlashTintShape().z + 1.0) - flashAmount) + flashAmount;
        float tintWeight = exp2(log2(saturate(d4HitFlashByMode(d4HitFlashTintShape().y, flash))) * hf.y);
        float3 flashColor = mat(ColorHitflashEnabled) > 0.5 ? d4HitFlashColor() : float3(0.0, 0.0, 0.0);
        float3 tinted = saturate((d4HitFlashTint() - 1.0) * tintWeight + 1.0) * color;
        float proximity = d4HitProximity(p, mat(UseHitFlashProximityMask), mat(HitFlashProximityDistance));
        color = proximity * ((tinted - color) + (flashColor - tinted) * saturate(flashBoosted)) + color;

        float metalness = lerp(d4Sample(metal, i.texcoord12().zw).x, mat(Metalness), noise);
        float wet = saturate(d4ActorSurfaceState().x + mat(WetnessBias));
        color = color * ((saturate(0.600000024 - metalness * 0.180000007) * -0.649999976) * wet + 1.0);

        // Frost: an ice tint where the frozen state and the vertex mask allow, off the subsurface.
        float subsurface = d4Sample(tex145, i.texcoord17().zw).x;
        float frostLow = saturate((vertexMask - 0.100000001) * 2.0);
        float frostHigh = exp2(log2(saturate((saturate(vertexMask) - 0.349999994) * 2.0)) * 5.0);
        float frostFine = frostLow * d4Sample(tex46, obj.xy * 1.25).x;
        float frostCoarse = d4Sample(tex46, obj.xy * 2.5).x * saturate(frostHigh);
        float frostBase = d4Sample(tex46, mad(uv0.xy, 2.0, d4FrostScroll())).x;
        float frost = (saturate(frostBase * (frostCoarse + frostLow * 0.699999988 * (frostFine * frostFine)) *
                                saturate(exp2(log2(d4BoundsAt(obj, 2) * 1.25) * 10.0))) *
                       (1.0 - subsurface)) *
                      d4ActorSurfaceState().y;
        color = lerp(color, float3(0.267358005, 0.363604009, 0.388909996), frost);
        float3 highlight = d4HighlightColor() * exp2(log2(1.0 - gDotV) * mat(ChrHighlightFresnelPower));
        float death = d4DeathDarken(mat(DeathDarkenDuration), d4Bloodiness());

        float rough = d4Sample(roughness, i.texcoord19().xy).x;
        float roughLayer = (d4Sample(tex115, uvLayer).x + d4Sample(tex115, uvN).x) * 0.5;
        float metalSat = saturate(metalness * 1.20000005);
        float em = glowMask * (1.0 - rim);
        float layerEm = ((d4Sample(tex99, uvN).x - em) + d4Sample(tex99, uvLayer).x) * noise;

        // The wipe: the map with the floor's map under it, kept where they reach 0.99.
        float wipe = d4SampleWith(tex12, dissolveSampler, i.texcoord15().zw).x + clamp(d4Sample(tex94, i.texcoord12().xy).x, 0.0, 0.99);

        D4ActorSurface s;
        s.albedo = mad(0.25, highlight, lerp(color, mat(DeathDarkenMultiplier) * color, death));
        s.roughness = lerp(rough, roughLayer, noise) * (wet * (metalness * 0.108000003 - 0.360000014) + 1.0);
        s.metal = metalSat - metalSat * frost;
        s.ao = d4Sample(ao, i.texcoord17().xy).x * mat(AOMultiplier);
        s.viewNormal = nv;
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul), (proximity * flashBoosted + em) + layerEm) /
                     d4Exposure(tex151, exposureSampler);
        s.visible = i.color0().x >= d4DitherThreshold(i.position().xy);
        s.alpha = (wipe >= 0.99 ? 1.0 : 0.0) * albedoMap.w;
        return s;
    }
};
