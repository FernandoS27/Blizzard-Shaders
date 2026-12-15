// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `boss_butcher_opaque_alphatest`: the plain monster (graphs/actor_monster_opaque.slang)
// with its own blood: two scrolls of a blood map around the bounds, raised by a power
// of the bloodiness, darken the albedo toward red. Its emissive mask is two maps, added
// or multiplied by the blend mode; no skin colour.

implementing d4_shaders;

#define mat(name) D4_MAT_##name
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

public struct BossButcher : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 t = i.viewTangent();
        float4 obj = i.texcoord7();
        float2 uv0 = i.texcoord8().xy;
        float vertexMask = i.texcoord10().z;

        float2 nbRaw = d4Sample(normal, i.texcoord12().zw).xy * 2.0;
        float2 nb = nbRaw - 1.0;
        float zb = sqrt(max(1.0 - nb.x * nb.x - nb.y * nb.y, 0.0));
        float3 bitangent = cross(g, t.xyz) * t.w;
        float3x3 tbn = float3x3(t.xyz, bitangent, g);
        float3 nv = mul(float3(nb, zb), tbn);

        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float gDotV = dot(v, normalize(g));

        // The hit flash's fresnel, the mapped normal leaning the geometric one by the influence.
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
        float ao = d4Sample(ao, i.texcoord12().xy).x;
        float frostLow = saturate((vertexMask - 0.100000001) * 2.0);
        float frostHigh = exp2(log2(saturate((saturate(vertexMask) - 0.349999994) * 2.0)) * 5.0);
        float frostFine = frostLow * d4Sample(tex46, obj.xy * 1.25).x;
        float frostCoarse = d4Sample(tex46, obj.xy * 2.5).x *
                            saturate(saturate(1.0 - exp2(log2(ao) * 15.0)) * frostHigh + frostHigh);
        float frostBase = d4Sample(tex46, mad(uv0, 2.0, d4FrostScroll())).x;
        float frost = d4ActorSurfaceState().y *
                      saturate(frostBase * (frostCoarse + frostLow * 0.699999988 * (frostFine * frostFine)) *
                               saturate(exp2(log2(d4BoundsAt(obj, 2) * 1.25) * 10.0)));
        float2 ice = d4Sample(tex49, obj.xy * 3.0).xy;
        float2 iceN = ice * 2.0 - 1.0;
        float3 nf = float3(frost * ((0.800000012 - nbRaw.x) + ice.x * 0.400000006) + nb.x,
                           frost * ((0.800000012 - nbRaw.y) + ice.y * 0.400000006) + nb.y,
                           frost * ((1.0 - zb) + (sqrt(max(1.0 - iceN.x * iceN.x - iceN.y * iceN.y, 0.0)) - 1.0) * 0.200000003) + zb);

        // Blood: the map scrolled down and up around the bounds, the bloodiness (or the
        // material's override) to a power lifting it.
        float angle = d4BoundsAngle(obj), down = 1.0 - d4BoundsAt(obj, 2);
        float scroll = d4Time() * 0.00499999989;
        float bloodMap = d4Sample(tex12, float2(angle * 0.75, (down + scroll) * 0.75)).x *
                         d4Sample(tex12, float2(angle * 3.0, (down - scroll) * 3.0)).x;
        float bloodiness = mat(BloodinessOverride) >= 0.0 ? mat(BloodinessOverride) : d4Bloodiness();
        float lift = exp2(log2(bloodiness) * mat(BloodinessPower)) - 1.0;
        float raised = saturate(saturate(bloodMap * mat(BloodinessMultiplier)) + lift) - lift;
        float blood = saturate(raised > -lift ? raised * 1.29999995 : 0.0);

        // Emission: two masks, the fresnel-weighted map and the colour.
        float mask1 = mat(EmissiveMultiplier) * d4Sample(tex86, i.texcoord13().xy).x;
        float mask2 = d4Sample(tex202, i.texcoord14().xy).x * mat(EmissiveMultiplier2);
        float mask = mat(EmissiveBlendMode) == 1.0 ? mask1 * mask2 : mask1 + mask2;
        float emFresnel = d4ActorFresnel(gDotV, mat(FresnelDoubleSided), mat(FresnelPowerEmissive), mat(FresnelSlopeEmissive));
        float emMap = d4Sample(tex201, i.texcoord13().zw).x * (mat(FresnelInverseEmissive) * (emFresnel * -2.0 + 1.0) + emFresnel);
        float2 uvColor = mat(EmissiveColorTextureUV) == 1.0 ? float2(d4BoundsAngle(obj), 1.0 - d4BoundsAt(obj, 2))
                                                            : i.texcoord14().zw;
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = mat(EmissiveColorSource) == 1.0 ? d4Sample(tex11, d4MatTexTransform(D4_MATTEX_EMISSIVE, uvColor)).xyz
                                                         : mat(EmissiveColor).xyz;

        float metalMap = d4Sample(metal, i.texcoord11().xy).x;
        float metalness = metalMap - metalMap * blood;
        float wet = saturate(d4ActorSurfaceState().x + mat(WetnessBias));
        float dying = saturate(d4AppearanceAge() / mat(DeathDarkenDuration));
        float death = saturate(dying * dying * (3.0 - dying * 2.0)) * (1.0 - floor(saturate(d4DeathDarkenHeld() * 10000.0)));

        // Albedo: toward the emissive colour, then the blood's red, the flash, the vertex
        // colour, wetness and frost.
        float4 albedoMap = d4Sample(albedo, i.texcoord11().zw);
        float3 color = lerp(albedoMap.xyz, emColor, emLerp);
        color = float3(lerp(color.x, 0.0511219986, blood), color.y - blood * color.y, color.z - blood * color.z);
        float3 tinted = saturate((d4HitFlashTint() - 1.0) * tintWeight + 1.0) * color;
        color = proximity * ((tinted - color) + (flashColor - tinted) * saturate(flashBoosted)) + color;
        float wetDarken = (saturate(0.800000012 - metalness * 0.24000001) * -0.649999976) * wet + 1.0;
        if (mat(UseVertexColor) > 0.5)
            color = color * (mat(VertexColorInfluence) * (i.color0().xyz - 1.0) + 1.0);
        color = lerp(color * wetDarken, float3(0.267358005, 0.363604009, 0.388909996), frost);
        float3 highlight = d4HighlightColor() * exp2(log2(1.0 - gDotV) * mat(ChrHighlightFresnelPower));
        float3 nvf = mul(nf, tbn);
        float glow = d4ActorRimGlow(normalize(nvf), d4BoundsHeight(obj));
        float4 over = d4ActorOverrideColor();
        float roughWet = lerp(d4Sample(roughness, uv0).x, 0.100000001, blood) *
                         (wet * (metalness * 0.0840000138 - 0.280000031) + 1.0);
        float metalSat = saturate(metalness * 1.20000005);
        float em = (mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier);

        D4ActorSurface s;
        s.albedo = lerp(mad(0.25, highlight, lerp(color, mat(DeathDarkenMultiplier) * color, death)), over.xyz,
                        over.w * glow);
        s.roughness = lerp(roughWet, 0.800000012, frost);
        s.metal = metalSat - metalSat * frost;
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = nvf;
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul), em + proximity * flashBoosted) /
                         d4Exposure(tex151, exposureSampler) +
                     glow;
        s.visible = i.color1().x >= d4DitherThreshold(i.position().xy);
        s.alpha = albedoMap.w;
        return s;
    }
};
