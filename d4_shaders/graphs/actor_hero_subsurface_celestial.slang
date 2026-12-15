// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The heroes' celestial subsurface (`hero_opaque_subsurface_celestial`): the mounts'
// three parallax-shifted layers through a gradient, laid on the albedo by a lerp, with the
// hero's frost, hit flash and override; the alpha dithered against the blue noise.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// Metal and AO in TEXCOORD12, albedo and the subsurface mask in 13, the normal and the dye
/// mask in 14, the translucency and the first layer in 15, the other two in 16; the
/// gradient's row mask in 17's xy.
public struct HeroLayoutSubsurfaceCelestial : IMonsterLayout
{
    public static MonsterUvs uvs(D4Interpolants i)
    {
        MonsterUvs u = (MonsterUvs)0;
        u.metal = i.texcoord12().xy;
        u.ao = i.texcoord12().zw;
        u.albedo = i.texcoord13().xy;
        u.subsurface = i.texcoord13().zw;
        u.normal = i.texcoord14().xy;
        u.translucency = i.texcoord15().xy;
        u.emissive = i.texcoord15().zw;
        return u;
    }
};

public struct HeroSubsurfaceCelestial : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        MonsterUvs uv = HeroLayoutSubsurfaceCelestial.uvs(i);
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 t = i.viewTangent();
        float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float2 uvDye = i.texcoord14().zw;
        float vertexMask = i.texcoord11().z;

        float maskMap = d4Sample(tex86, mat(ZSwitchUVsetsEmissive) == 1.0 ? uv0.zw : uv0.xy).x;
        float mask = heroSmooth01(saturate(maskMap * 3.33333325));
        float ao = lerp(d4Sample(ao, uv.ao).x, 1.0, mask);

        // The mask flattens the normal toward the surface's.
        float2 nb = d4Sample(normal, uv.normal).xy * 2.0 - 1.0;
        float zb = sqrt(max(1.0 - nb.x * nb.x - nb.y * nb.y, 0.0));
        float3 n = float3(nb.x - nb.x * mask, nb.y - nb.y * mask, (1.0 - zb) * mask + zb);
        float3 bitangent = cross(g, t.xyz) * t.w;
        float3x3 tbn = float3x3(t.xyz, bitangent, g);
        float3 nv = mul(n, tbn);

        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float gDotV = dot(v, normalize(g));
        float height = d4BoundsHeight(obj);

        float3 hn = float3(nv.z * g.x + nv.x * g.z, nv.z * g.y + nv.y * g.z, nv.z * g.z);
        float3 flashN = (normalize(hn) - g) * mat(HitFlashNormalMapInfluence) + g;
        float flash = saturate(exp2(log2(abs(dot(vd, flashN))) * mat(HitFlashFresnelPower)) * mat(HitFlashFresnelSlope));

        // Frost: the hero's, on the mask's lifted AO.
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
        float3 nf = float3(frost * ((-0.200000003 - n.x) + ice.x * 0.400000006) + n.x,
                           frost * ((-0.200000003 - n.y) + ice.y * 0.400000006) + n.y,
                           frost * ((1.0 - n.z) + (sqrt(max(1.0 - iceN.x * iceN.x - iceN.y * iceN.y, 0.0)) - 1.0) * 0.200000003) + n.z);
        float3 nvf = mul(nf, tbn);
        float3 nfin = normalize(nvf);

        // The three layers, each pushed along the view by its depth.
        float3 tv = crystalTangentView(-p, g, t);
        float rv = rsqrt(dot(tv, tv));
        float d3 = mat(Emissive3ParallaxDepth) - 0.5;
        float2 uv3 = float2(i.texcoord16().z - (tv.x * d3) * rv, (tv.y * d3) * rv + i.texcoord16().w);
        float d2 = mat(Emissive2ParallaxDepth) - 0.5;
        float2 uv2 = float2(i.texcoord16().x - (tv.x * d2) * rv, (tv.y * d2) * rv + i.texcoord16().y);
        float d1 = mat(Emissive1ParallaxDepth) - 0.5;
        float2 uv1 = float2(uv.emissive.x - (tv.x * d1) * rv, (tv.y * d1) * rv + uv.emissive.y);
        float row = 1.0 - d4Sample(tex93, i.texcoord17().xy).x * mat(ColorGradientV);
        float e3 = d4Sample(tex203, uv3).x;
        float e2 = d4Sample(tex202, uv2).x;
        float e1 = d4Sample(tex201, uv1).x;
        float flow = mad(e1, e2, e3);

        float4 dyeTex = d4Sample(tex56, uv0.xy);
        float lo = (dyeTex.x - mat(DyeRampLevelsMin)) * 0.5 / (mat(DyeRampLevelsMid) - mat(DyeRampLevelsMin));
        float hi = (dyeTex.x - mat(DyeRampLevelsMid)) * 0.5 / (mat(DyeRampLevelsMax) - mat(DyeRampLevelsMid)) + 0.5;
        float ramp = lerp(lo, hi, dyeTex.x);
        float rough = d4Sample(roughness, uv0.xy).x;
        float3 albedoMap = d4Sample(albedo, uv.albedo).xyz;
        float3 dyed = albedoMap;
        float dyedRough = rough;
        uint channel = (d4Sample(tex54, uvDye).x <= 0.0 || !d4DyesOn()) ? 0u
                                                                         : (uint(d4Sample(tex54, uvDye).x * 255.0) >> 5) + 1u;
        if (channel != 0u)
        {
            uint dye = channel - 1u;
            uint rowDye = dye * 3u;
            float t2 = ramp * 2.0;
            if (ramp > 0.5)
                dyed = lerp(d4DyeRamp(rowDye + 1u).xyz, d4DyeRamp(rowDye + 2u).xyz, t2 - 1.0);
            else
                dyed = lerp(d4DyeRamp(rowDye).xyz, d4DyeRamp(rowDye + 1u).xyz, t2);
            dyedRough = saturate(d4DyeRoughness(dye) + rough);
        }
        float metalness = mat(UsesDyeOpacityPackedTexture) > 0.5 ? dyeTex.z : d4Sample(metal, uv.metal).x;

        float tintFresnel = d4HitFlashByMode(d4HitFlashTintShape().y, flash);
        float4 hf = d4HitFlash();
        float flashAmount = (hf.w * exp2(log2(saturate(d4HitFlashByMode(hf.z, flash))) * hf.y)) * hf.x;
        float tintWeight = exp2(log2(saturate(tintFresnel)) * hf.y);
        float flashBoosted = d4Wetness().x * (flashAmount * (d4HitFlashTintShape().z + 1.0) - flashAmount) + flashAmount;

        // The gradient over the dyed albedo, the override on the mapped normal's rim, then
        // the hit flash, the wetness and the frost.
        float3 gradient = d4SampleWith(tex89, dissolveSampler, float2(flow, row)).xyz;
        float3 base = lerp(albedoMap, dyed, mat(UsesDyeOpacityPackedTexture) > 0.5 ? dyeTex.y : 1.0);
        float3 color = lerp(base, gradient, mat(AlbedoGradientMapLerp));
        float glowBefore = d4ActorRimGlow(normalize(nv), height);
        float4 over = d4ActorOverrideColor();
        color = lerp(color, over.xyz, over.w * glowBefore);
        float flashMix = saturate(flashBoosted);
        float3 flashColor = mat(ColorHitflashEnabled) > 0.5 ? d4HitFlashColor() : float3(0.0, 0.0, 0.0);
        float3 tinted = saturate((d4HitFlashTint() - 1.0) * tintWeight + 1.0) * color;
        float wet = saturate(d4ActorSurfaceState().x + mat(WetnessBias));
        float proximity = d4HitProximity(p, mat(UseHitFlashProximityMask), mat(HitFlashProximityDistance));
        float wetDarken = (saturate(0.800000012 - metalness * 0.24000001) * -0.649999976) * wet + 1.0;
        color = (proximity * ((tinted - color) + (flashColor - tinted) * flashMix) + color) * wetDarken;
        float3 highlight = d4HighlightColor() * exp2(log2(1.0 - gDotV) * mat(ChrHighlightFresnelPower));
        float glow = d4ActorRimGlow(nfin, height);
        float3 lit = mad(0.25, highlight, lerp(color, float3(0.267358005, 0.363604009, 0.388909996), frost));
        float metalSat = saturate(metalness * 1.20000005);
        float edge = saturate((maskMap - 0.100000001) * 2.5);
        float coverage = (d4Sample(albedo, uv.albedo).w * i.color0().x) * mat(AlphaBrightnessGlobal);

        D4ActorSurface s;
        s.albedo = lerp(lit, over.xyz, over.w * glow);
        s.roughness = lerp((wet * (metalness * 0.0840000138 - 0.280000031) + 1.0) * lerp(dyedRough, 0.899999976, mask),
                           0.800000012, frost);
        s.metal = metalSat - metalSat * frost;
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = nvf;
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         ((((edge * edge) * flow) * mat(EmissiveMultiplier)) * (3.0 - edge * 2.0) + glowBefore) +
                             proximity * flashBoosted) /
                         d4Exposure(tex151, exposureSampler) +
                     glow;
        s.visible = coverage >= d4DitherThreshold(i.position().xy);
        s.alpha = s.visible ? 1.0 : 0.0;
        return s;
    }
};
