// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The mounts' lightning (`mount_opaque_lightning`): the mount surface whose lightning map
// (94) moves two bolts along its gradient, a sine falloff each; the bolts whiten the
// albedo and add to the emission, one of them read through a bump offset.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// Metal and albedo in TEXCOORD12, AO and the normal in 13, the dye mask and the emissive
/// map in 14, the lightning map in 15.
public struct MountLightning<O : IMountOpacity> : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 t = i.viewTangent();
        float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float4 uvA = i.texcoord12(), uvB = i.texcoord13(), uvC = i.texcoord14();
        float2 uvL = i.texcoord15().xy;
        float vertexMask = i.texcoord11().z;

        // The bolts: the map's gradient moved, a sine falloff each; the second leads by 0.3.
        float move = (1.0 - d4Sample(tex94, uvL).z) + mat(LightningHorseMovement);
        // Pi one ulp high, as the game spells it.
        float pi = asfloat(0x40490FDCu);
        float s1 = abs(sin(saturate(move + 0.300000012) * pi));
        float s2 = abs(sin(saturate(move) * pi));
        float f1 = saturate((0.5 / mat(LightningHorseFalloff1)) * ((mat(LightningHorseFalloff1) * 2.0 - 1.0) + s1));
        float f2 = saturate((0.5 / mat(LightningHorseFalloff2)) * ((mat(LightningHorseFalloff2) * 2.0 - 1.0) + s2));

        float2 nbRaw = d4Sample(normal, uvB.zw).xy * 2.0;
        float2 nb = nbRaw - 1.0;
        float zb = sqrt(max(1.0 - nb.x * nb.x - nb.y * nb.y, 0.0));
        float3 n = float3(nb, zb);
        float3 bitangent = cross(g, t.xyz) * t.w;
        float3x3 tbn = float3x3(t.xyz, bitangent, g);
        float3 nv = mul(n, tbn);

        float3 tv = crystalTangentView(-p, g, t);
        float rv = rsqrt(dot(tv, tv));
        float2 uvBump = float2(((mat(BumpOffsetHeightRatio) * -1.5) * tv.x) * rv + uv0.x,
                               ((mat(BumpOffsetHeightRatio) * 1.5) * tv.y) * rv + uv0.y);
        float i2 = d4Sample(tex94, uvL).y * mat(LightningHorseIntensity2);
        float i1 = (d4Sample(tex94, uvBump).x * f1) * mat(LightningHorseIntensity1);
        float bolt = saturate(i1 + f2 * i2);

        float ao = d4Sample(ao, uvB.xy).x;
        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float gDotV = dot(v, normalize(g));
        float height = d4BoundsHeight(obj);

        float4 dyeTex = d4Sample(tex56, uv0.xy);
        float lo = (dyeTex.x - mat(DyeRampLevelsMin)) * 0.5 / (mat(DyeRampLevelsMid) - mat(DyeRampLevelsMin));
        float hi = (dyeTex.x - mat(DyeRampLevelsMid)) * 0.5 / (mat(DyeRampLevelsMax) - mat(DyeRampLevelsMid)) + 0.5;
        float ramp = lerp(lo, hi, dyeTex.x);
        float rough = d4Sample(roughness, uv0.xy).x;
        float4 albedoBase = d4Sample(albedo, uvA.zw);
        float3 albedoMap = lerp(albedoBase.xyz, 1.0, bolt * f2);
        float metalness = mat(UsesDyeOpacityPackedTexture) > 0.5 ? dyeTex.z : d4Sample(metal, uvA.xy).x;
        float3 dyed = albedoMap;
        float dyedRough = rough;
        uint channel = (d4Sample(tex54, uvC.xy).x <= 0.0 || !d4DyesOn()) ? 0u
                                                                           : (uint(d4Sample(tex54, uvC.xy).x * 255.0) >> 5) + 1u;
        if (channel != 0u)
        {
            uint dye = channel - 1u;
            uint row = dye * 3u;
            float t2 = ramp * 2.0;
            if (ramp > 0.5)
                dyed = lerp(d4DyeRamp(row + 1u).xyz, d4DyeRamp(row + 2u).xyz, t2 - 1.0);
            else
                dyed = lerp(d4DyeRamp(row).xyz, d4DyeRamp(row + 1u).xyz, t2);
            dyedRough = saturate(d4DyeRoughness(dye) + rough);
        }

        float mask = d4Sample(tex86, mat(ZSwitchUVsetsEmissive) == 1.0 ? uv0.zw : uv0.xy).x;
        float emFresnel = d4ActorFresnel(gDotV, mat(FresnelDoubleSided), mat(FresnelPowerEmissive), mat(FresnelSlopeEmissive));
        float emMap = d4Sample(tex201, uvC.zw).x * (mat(FresnelInverseEmissive) * (emFresnel * -2.0 + 1.0) + emFresnel);
        float boltEmission = i1 + (i2 * 2.0) * f2;

        float glow = d4ActorRimGlow(normalize(nv), height);
        float4 over = d4ActorOverrideColor();
        float3 color = lerp(albedoMap, dyed, mat(UsesDyeOpacityPackedTexture) > 0.5 ? dyeTex.y : 1.0);
        color = lerp(color, over.xyz, over.w * glow);
        float wet = saturate(d4ActorSurfaceState().x + mat(WetnessBias));
        float wetDarken = (saturate(0.800000012 - metalness * 0.24000001) * -0.649999976) * wet + 1.0;
        if (mat(UseVertexColor) > 0.5)
            color = (mat(VertexColorInfluence) * (i.color0().xyz - 1.0) + 1.0) * color;
        color = color * wetDarken;

        float frostLow = saturate((vertexMask - 0.100000001) * 2.0);
        float frostHigh = exp2(log2(saturate((saturate(vertexMask) - 0.349999994) * 2.0)) * 5.0);
        float frostFine = frostLow * d4Sample(tex46, obj.xy * 1.25).x;
        float frostCoarse = d4Sample(tex46, obj.xy * 2.5).x *
                            saturate(saturate(1.0 - exp2(log2(ao) * 15.0)) * frostHigh + frostHigh);
        float frostBase = d4Sample(tex46, mad(uv0.xy, 2.0, d4FrostScroll())).x;
        float frost = d4ActorSurfaceState().y *
                      saturate(frostBase * (frostCoarse + frostLow * 0.699999988 * (frostFine * frostFine)) *
                               saturate(exp2(log2(d4BoundsAt(obj, 2) * 1.25) * 10.0)));
        color = lerp(color, float3(0.267358005, 0.363604009, 0.388909996), frost);
        float3 highlight = d4HighlightColor() * exp2(log2(1.0 - gDotV) * mat(ChrHighlightFresnelPower));
        float death = d4DeathDarken(mat(DeathDarkenDuration), d4Bloodiness());
        float metalSat = saturate(metalness * 1.20000005);

        D4ActorSurface s;
        s.albedo = mad(0.25, highlight, lerp(color, mat(DeathDarkenMultiplier) * color, death));
        s.roughness = lerp(dyedRough * (wet * (metalness * 0.0840000138 - 0.280000031) + 1.0), 0.800000012, frost);
        s.metal = metalSat - metalSat * frost;
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = mul(hairFrostBend(nbRaw, nb, zb, obj, frost), tbn);
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (mat(EmissiveTextureMultiplier) * ((emMap + mat(EmissiveAddMultiplier) * boltEmission) + mask)) *
                                 mat(EmissiveMultiplier) +
                             glow) /
                     d4Exposure(tex151, exposureSampler);
        s.visible = i.color1().x >= d4DitherThreshold(i.position().xy);
        s.alpha = O.alpha(albedoBase.w, i);
        return s;
    }
};
