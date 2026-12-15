// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The bandaged monsters (`monster_opaque_bandages`): the plain monster surface with a
// stain wrapped around the bounds on an axis of the material's choice, the blood on a map
// of its own, the occlusion from the vertex colour, and a fuzzy sheen off a mask.

implementing d4_shaders;

#define mat(name) D4_MAT_##name
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// The stain: the blood map laid around the bounds about the chosen axis (x, y or z by
/// the axes' turn), mirrored when the material inverts it.
float monsterBandageStain(float4 obj)
{
    float dir = mat(CylindricalUVProjectionDirection);
    float3 o = obj.xyz, lo = d4BoundsMin().xyz, hi = d4BoundsMax().xyz;
    float3 p = dir == 1.0 ? o.zxy : (dir == 2.0 ? o.yzx : o);
    float3 a = dir == 1.0 ? lo.zxy : (dir == 2.0 ? lo.yzx : lo);
    float3 b = dir == 1.0 ? hi.zxy : (dir == 2.0 ? hi.yzx : hi);
    p = mat(InvertCylindricalUVs) > 0.5 ? -p : p;
    float3 f = (p - a) / (b - a);
    float angle = atan2(f.y * 2.0 - 1.0, f.x * 2.0 - 1.0) * 0.159154937 + 0.5;
    float height = 1.0 - f.z;
    // The gradient follows the angle folded at 0.25 and 0.75, as the blood's does.
    float folded = frac(angle);
    folded = (folded < 0.75 ? 0.0 : 1.0) * (folded * -2.0 + 1.5) + folded;
    folded = (folded > 0.25 ? 0.0 : 1.0) * (folded * -2.0 + 0.5) + folded;
    float2 grad = float2(folded, height);
    return saturate(tex159.SampleGrad(d4Sampler0, float2(angle, height), d4DdxCoarse(grad), d4DdyCoarse(grad)).x);
}

/// Metal and the emissive map in TEXCOORD12, albedo and the normal in 13, the emissive
/// colour in 14's xy; the fuzz mask on the first UV set.
public struct MonsterBandages : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 t = i.viewTangent();
        float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float vertexMask = i.texcoord11().z;
        float ao = i.color0().x * asfloat(0x3EB33334u) + 0.649999976;

        float2 nbRaw = d4Sample(normal, i.texcoord13().zw).xy * 2.0;
        float2 nb = nbRaw - 1.0;
        float zb = sqrt(max(1.0 - nb.x * nb.x - nb.y * nb.y, 0.0));
        float3 bitangent = cross(g, t.xyz) * t.w;
        float3x3 tbn = float3x3(t.xyz, bitangent, g);
        float3 nv = mul(float3(nb, zb), tbn);

        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float gDotV = dot(v, normalize(g));

        float3 hn = float3(nv.z * g.x + nv.x * g.z, nv.z * g.y + nv.y * g.z, nv.z * g.z);
        float3 flashN = (normalize(hn) - g) * mat(HitFlashNormalMapInfluence) + g;
        float flash = saturate(exp2(log2(abs(dot(vd, flashN))) * mat(HitFlashFresnelPower)) * mat(HitFlashFresnelSlope));
        float4 hf = d4HitFlash();
        float flashAmount = (hf.w * exp2(log2(saturate(d4HitFlashByMode(hf.z, flash))) * hf.y)) * hf.x;
        float flashBoosted = d4Wetness().x * (flashAmount * (d4HitFlashTintShape().z + 1.0) - flashAmount) + flashAmount;
        float tintWeight = exp2(log2(saturate(d4HitFlashByMode(d4HitFlashTintShape().y, flash))) * hf.y);
        float3 flashColor = mat(ColorHitflashEnabled) > 0.5 ? d4HitFlashColor() : float3(0.0, 0.0, 0.0);
        float proximity = d4HitProximity(p, mat(UseHitFlashProximityMask), mat(HitFlashProximityDistance));

        // Frost: an ice tint and normal where the frozen state and the vertex mask allow.
        float frostLow = saturate((vertexMask - 0.100000001) * 2.0);
        float frostHigh = exp2(log2(saturate((saturate(vertexMask) - 0.349999994) * 2.0)) * 5.0);
        float frostFine = frostLow * d4Sample(tex46, obj.xy * 1.25).x;
        float frostCoarse = d4Sample(tex46, obj.xy * 2.5).x *
                            saturate(saturate(1.0 - exp2(log2(ao) * 15.0)) * frostHigh + frostHigh);
        float frostBase = d4Sample(tex46, mad(uv0.xy, 2.0, d4FrostScroll())).x;
        float frost = d4ActorSurfaceState().y *
                      saturate(frostBase * (frostCoarse + frostLow * 0.699999988 * (frostFine * frostFine)) *
                               saturate(exp2(log2(d4BoundsAt(obj, 2) * 1.25) * 10.0)));
        float2 ice = d4Sample(tex49, obj.xy * 3.0).xy;
        float2 iceN = ice * 2.0 - 1.0;
        float3 nf = float3(frost * ((0.800000012 - nbRaw.x) + ice.x * 0.400000006) + nb.x,
                           frost * ((0.800000012 - nbRaw.y) + ice.y * 0.400000006) + nb.y,
                           frost * ((1.0 - zb) + (sqrt(max(1.0 - iceN.x * iceN.x - iceN.y * iceN.y, 0.0)) - 1.0) * 0.200000003) + zb);

        float mask = d4Sample(tex86, mat(ZSwitchUVsetsEmissive) == 1.0 ? uv0.zw : uv0.xy).x;
        float emFresnel = d4ActorFresnel(gDotV, mat(FresnelDoubleSided), mat(FresnelPowerEmissive), mat(FresnelSlopeEmissive));
        float emMap = d4Sample(tex201, i.texcoord12().zw).x * (mat(FresnelInverseEmissive) * (emFresnel * -2.0 + 1.0) + emFresnel);
        float2 uvColor = mat(EmissiveColorTextureUV) == 1.0 ? float2(d4BoundsAngle(obj), 1.0 - d4BoundsAt(obj, 2))
                                                            : i.texcoord14().xy;
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = mat(EmissiveColorSource) == 1.0 ? d4Sample(tex11, d4MatTexTransform(D4_MATTEX_EMISSIVE, uvColor)).xyz
                                                         : mat(EmissiveColor).xyz;

        float blood = d4ActorBlood(tex160, obj, mat(BloodinessBias), mat(BloodColor).w);
        float metalMap = d4Sample(metal, i.texcoord12().xy).x;
        float metalness = metalMap - metalMap * blood;
        float wet = saturate(d4ActorSurfaceState().x + mat(WetnessBias));

        float4 a = d4Sample(albedo, i.texcoord13().xy);
        float3 base = lerp(a.xyz, mat(BloodColor).xyz, monsterBandageStain(obj));
        bool skin = mat(SkinEmissive) > 0.5;
        if (skin)
            base = lerp(base, mat(Color).xyz, mat(ColorLerp));
        float3 color = lerp(base, emColor, emLerp);
        color = lerp(color, mat(BloodColor).xyz, blood);
        float3 tinted = saturate((d4HitFlashTint() - 1.0) * tintWeight + 1.0) * color;
        color = proximity * ((tinted - color) + (flashColor - tinted) * saturate(flashBoosted)) + color;
        float wetDarken = (saturate(0.800000012 - metalness * 0.24000001) * -0.649999976) * wet + 1.0;
        if (mat(UseVertexColor) > 0.5)
            color = color * (mat(VertexColorInfluence) * (i.color0().xyz - 1.0) + 1.0);
        color = color * wetDarken;
        color = lerp(color, float3(0.267358005, 0.363604009, 0.388909996), frost);
        float3 highlight = d4HighlightColor() * exp2(log2(1.0 - gDotV) * mat(ChrHighlightFresnelPower));
        float death = d4DeathDarken(mat(DeathDarkenDuration), d4DeathDarkenHeld());
        float3 nvf = mul(nf, tbn);
        float3 n = normalize(nvf);
        float glow = d4ActorRimGlow(n, d4BoundsHeight(obj));
        float4 over = d4ActorOverrideColor();
        color = lerp(mad(0.25, highlight, lerp(color, mat(DeathDarkenMultiplier) * color, death)), over.xyz, over.w * glow);

        float roughWet = lerp(d4Sample(roughness, uv0.xy).x, 0.100000001, blood) *
                         (wet * (metalness * 0.0840000138 - 0.280000031) + 1.0);
        float metalSat = saturate(metalness * 1.20000005);
        float em = (mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier);

        D4ActorSurface s;
        s.albedo = lerp(d4ClothFuzz(color, vd, n, mat(FuzzyShadingEffect), mat(FuzzyShadingPower)), color,
                        saturate(1.0 - d4Sample(tex108, uv0.xy).x));
        s.roughness = lerp(roughWet, 0.800000012, frost);
        s.metal = metalSat - metalSat * frost;
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = nvf;
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (1.0 - clamp(blood, 0.0, 1.0) * 0.920000017) * (skin ? mat(EmissiveMin) * (1.0 - em) + em : em) +
                             proximity * flashBoosted) /
                         d4Exposure(tex151, exposureSampler) +
                     glow;
        s.visible = i.color1().x >= d4DitherThreshold(i.position().xy);
        s.alpha = a.w;
        return s;
    }
};
