// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The mounts' other surfaces: the subsurface (`mount_opaque_subsurface` and its alpha
// test), the mount's dyes over one normal map.

implementing d4_shaders;

#define mat(name) D4_MAT_##name
// The CBMatTex row of the emissive colour map's transform (the translator's, as read).
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// Metal and the subsurface mask in TEXCOORD12, albedo and AO in 13, the normal and the
/// dye mask in 14, the translucency and the emissive map in 15, the emissive colour in 16.
public struct MountLayoutSubsurface : IMonsterLayout
{
    public static MonsterUvs uvs(D4Interpolants i)
    {
        MonsterUvs u = (MonsterUvs)0;
        u.metal = i.texcoord12().xy;
        u.subsurface = i.texcoord12().zw;
        u.albedo = i.texcoord13().xy;
        u.ao = i.texcoord13().zw;
        u.normal = i.texcoord14().xy;
        u.translucency = i.texcoord15().xy;
        u.emissive = i.texcoord15().zw;
        u.emissiveColor = i.texcoord16().xy;
        return u;
    }
};

/// `mount_opaque_subsurface`: the mount's dye and emission on one normal map, no vertex
/// colour; the wetness darkens less, frost spares the subsurface and bends no normal,
/// and leaves the roughness be.
public struct MountSubsurface : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        MonsterUvs uv = MountLayoutSubsurface.uvs(i);
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 t = i.viewTangent();
        float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float2 uvDye = i.texcoord14().zw;
        float vertexMask = i.texcoord11().z;

        float2 nb = d4Sample(normal, uv.normal).xy * 2.0 - 1.0;
        float3 n = float3(nb, sqrt(max(1.0 - nb.x * nb.x - nb.y * nb.y, 0.0)));
        float3 bitangent = cross(g, t.xyz) * t.w;
        float3x3 tbn = float3x3(t.xyz, bitangent, g);
        float3 nv = mul(n, tbn);

        float ao = d4Sample(ao, uv.ao).x;
        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float gDotV = dot(v, normalize(g));
        float height = d4BoundsHeight(obj);

        // The dye: as the mount's.
        float4 dyeTex = d4Sample(tex56, uv0.xy);
        float lo = (dyeTex.x - mat(DyeRampLevelsMin)) * 0.5 / (mat(DyeRampLevelsMid) - mat(DyeRampLevelsMin));
        float hi = (dyeTex.x - mat(DyeRampLevelsMid)) * 0.5 / (mat(DyeRampLevelsMax) - mat(DyeRampLevelsMid)) + 0.5;
        float ramp = lerp(lo, hi, dyeTex.x);
        float rough = d4Sample(roughness, uv0.xy).x;
        float3 albedoMap = d4Sample(albedo, uv.albedo).xyz;
        float metalness = mat(UsesDyeOpacityPackedTexture) > 0.5 ? dyeTex.z : d4Sample(metal, uv.metal).x;
        float3 dyed = albedoMap;
        float dyedRough = rough;
        uint channel = (d4Sample(tex54, uvDye).x <= 0.0 || !d4DyesOn()) ? 0u
                                                                         : (uint(d4Sample(tex54, uvDye).x * 255.0) >> 5) + 1u;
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

        // Emission: the mask, the fresnel-weighted map and the colour.
        float2 uvEm = mat(ZSwitchUVsetsEmissive) == 1.0 ? uv0.zw : uv0.xy;
        float mask = d4Sample(tex86, uvEm).x;
        float emFresnel = d4ActorFresnel(gDotV, mat(FresnelDoubleSided), mat(FresnelPowerEmissive), mat(FresnelSlopeEmissive));
        float emMap = d4Sample(tex201, uv.emissive).x * (mat(FresnelInverseEmissive) * (emFresnel * -2.0 + 1.0) + emFresnel);
        float2 uvColor = mat(EmissiveColorTextureUV) == 1.0 ? float2(d4BoundsAngle(obj), 1.0 - d4BoundsAt(obj, 2))
                                                            : uv.emissiveColor;
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = mat(EmissiveColorSource) == 1.0 ? d4Sample(tex11, d4MatTexTransform(D4_MATTEX_EMISSIVE, uvColor)).xyz
                                                         : mat(EmissiveColor).xyz;

        float glow = d4ActorRimGlow(normalize(nv), height);
        float4 over = d4ActorOverrideColor();
        float3 base = lerp(albedoMap, dyed, mat(UsesDyeOpacityPackedTexture) > 0.5 ? dyeTex.y : 1.0);
        float3 color = lerp(base, emColor, emLerp);
        color = lerp(color, over.xyz, over.w * glow);
        float wet = saturate(d4ActorSurfaceState().x + mat(WetnessBias));
        color = ((saturate(0.600000024 - metalness * 0.180000007) * -0.649999976) * wet + 1.0) * color;

        float frostLow = saturate((vertexMask - 0.100000001) * 2.0);
        float frostFine = frostLow * d4Sample(tex46, obj.xy * 1.25).x;
        float frostCoarse = d4Sample(tex46, obj.xy * 2.5).x *
                            saturate(exp2(log2(saturate((saturate(vertexMask) - 0.349999994) * 2.0)) * 5.0));
        float frostBase = d4Sample(tex46, mad(uv0.xy, 2.0, d4FrostScroll())).x;
        float subsurface = d4Sample(tex145, uv.subsurface).x;
        float frost = (saturate(frostBase * (frostCoarse + frostLow * 0.699999988 * (frostFine * frostFine)) *
                                saturate(exp2(log2(d4BoundsAt(obj, 2) * 1.25) * 10.0))) *
                       (1.0 - subsurface)) *
                      d4ActorSurfaceState().y;
        color = lerp(color, float3(0.267358005, 0.363604009, 0.388909996), frost);
        float3 highlight = d4HighlightColor() * exp2(log2(1.0 - gDotV) * mat(ChrHighlightFresnelPower));
        float death = d4DeathDarken(mat(DeathDarkenDuration), d4Bloodiness());
        float metalSat = saturate(metalness * 1.20000005);

        D4ActorSurface s;
        s.albedo = mad(0.25, highlight, lerp(color, mat(DeathDarkenMultiplier) * color, death));
        s.roughness = (wet * (metalness * 0.108000003 - 0.360000014) + 1.0) * dyedRough;
        s.metal = metalSat - metalSat * frost;
        s.ao = ao * mat(AOMultiplier);
        s.viewNormal = nv;
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier) + glow) /
                     d4Exposure(tex151, exposureSampler);
        s.visible = i.color0().x >= d4DitherThreshold(i.position().xy);
        s.alpha = d4Sample(albedo, uv.albedo).w;
        return s;
    }
};
