// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The mounts' celestial subsurface (`mount_opaque_subsurface_celestial`): the mount
// subsurface with three parallax-shifted emissive layers through a gradient, under a
// mask that also flattens the normal and smooths the AO and the roughness.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// Metal and albedo in TEXCOORD12, the subsurface mask and AO in 13, the normal and the
/// dye mask in 14, the translucency and the first emissive layer in 15, the other two in 16.
public struct MountLayoutSubsurfaceCelestial : IMonsterLayout
{
    public static MonsterUvs uvs(D4Interpolants i)
    {
        MonsterUvs u = (MonsterUvs)0;
        u.metal = i.texcoord12().xy;
        u.albedo = i.texcoord12().zw;
        u.subsurface = i.texcoord13().xy;
        u.ao = i.texcoord13().zw;
        u.normal = i.texcoord14().xy;
        u.translucency = i.texcoord15().xy;
        u.emissive = i.texcoord15().zw;
        u.emissiveColor = i.texcoord16().xy;
        return u;
    }
};

public struct MountSubsurfaceCelestial : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        MonsterUvs uv = MountLayoutSubsurfaceCelestial.uvs(i);
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 t = i.viewTangent();
        float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float2 uvDye = i.texcoord14().zw;
        float vertexMask = i.texcoord11().z;

        float maskMap = d4Sample(tex86, mat(ZSwitchUVsetsEmissive) == 1.0 ? uv0.zw : uv0.xy).x;
        float mask = heroSmooth01(saturate(maskMap * 3.33333325));

        // The mask flattens the normal toward the surface's.
        float2 nb = d4Sample(normal, uv.normal).xy * 2.0 - 1.0;
        float zb = sqrt(max(1.0 - nb.x * nb.x - nb.y * nb.y, 0.0));
        float3 n = float3(nb.x - nb.x * mask, nb.y - nb.y * mask, (1.0 - zb) * mask + zb);
        float3 bitangent = cross(g, t.xyz) * t.w;
        float3x3 tbn = float3x3(t.xyz, bitangent, g);
        float3 nv = mul(n, tbn);

        float ao = d4Sample(ao, uv.ao).x;
        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float gDotV = dot(v, normalize(g));
        float height = d4BoundsHeight(obj);

        // The three layers, each pushed along the view by its depth.
        float3 tv = crystalTangentView(-p, g, t);
        float rv = rsqrt(dot(tv, tv));
        float d3 = mat(Emissive3ParallaxDepth) - 0.5;
        float2 uv3 = float2(i.texcoord16().z - (tv.x * d3) * rv, (tv.y * d3) * rv + i.texcoord16().w);
        float d2 = mat(Emissive2ParallaxDepth) - 0.5;
        float2 uv2 = float2(i.texcoord16().x - (tv.x * d2) * rv, (tv.y * d2) * rv + i.texcoord16().y);
        float d1 = mat(Emissive1ParallaxDepth) - 0.5;
        float2 uv1 = float2(uv.emissive.x - (tv.x * d1) * rv, (tv.y * d1) * rv + uv.emissive.y);
        float e3 = d4Sample(tex203, uv3).x;
        float e2 = d4Sample(tex202, uv2).x;
        float e1 = d4Sample(tex201, uv1).x;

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

        float flow = mad(e1, e2, e3);
        float3 emColor = d4SampleWith(tex89, dissolveSampler, float2(flow, 0.200000003)).xyz;

        float glow = d4ActorRimGlow(normalize(nv), height);
        float4 over = d4ActorOverrideColor();
        float3 base = lerp(albedoMap, dyed, mat(UsesDyeOpacityPackedTexture) > 0.5 ? dyeTex.y : 1.0);
        float3 color = lerp(base, emColor, mask);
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
        float edge = saturate((maskMap - 0.100000001) * 2.5);

        D4ActorSurface s;
        s.albedo = mad(0.25, highlight, lerp(color, mat(DeathDarkenMultiplier) * color, death));
        s.roughness = (wet * (metalness * 0.108000003 - 0.360000014) + 1.0) * lerp(dyedRough, 0.899999976, mask);
        s.metal = metalSat - metalSat * frost;
        s.ao = mat(AOMultiplier) * lerp(ao, 1.0, mask);
        s.viewNormal = nv;
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (((edge * edge) * flow) * mat(EmissiveMultiplier)) * (3.0 - edge * 2.0) + glow) /
                     d4Exposure(tex151, exposureSampler);
        s.visible = i.color0().x >= d4DitherThreshold(i.position().xy);
        s.alpha = d4Sample(albedo, uv.albedo).w;
        return s;
    }
};
