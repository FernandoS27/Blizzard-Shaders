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
        float mask = d4SmoothCurve(saturate(maskMap * 3.33333325));
        float ao = lerp(d4Sample(ao, uv.ao).x, 1.0, mask);

        // The mask flattens the normal toward the surface's.
        float2 baseXy = d4Sample(normal, uv.normal).xy * 2.0 - 1.0;
        float baseZ = d4NormalZ(baseXy);
        float3 n = float3(baseXy.x - baseXy.x * mask, baseXy.y - baseXy.y * mask, (1.0 - baseZ) * mask + baseZ);
        float3x3 tbn = i.tangentFrame();
        float3 nv = mul(n, tbn);

        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float gDotV = dot(v, normalize(g));
        float height = d4BoundsHeight(obj);

        float flash = d4HitFlashFresnel(nv, g, vd);

        // Frost: the hero's, on the mask's lifted AO.
        float frost = d4ActorSurfaceState().y * d4FrostCover(vertexMask, ao, obj, uv0.xy);
        float3 nFrosted = d4FrostNormal(n, frost, obj);
        float3 nvFrosted = mul(nFrosted, tbn);
        float3 nvFrostedUnit = normalize(nvFrosted);

        // The three layers, each pushed along the view by its depth.
        float3 tanView = d4TangentView(-p, g, t);
        float invViewLen = rsqrt(dot(tanView, tanView));
        float depth3 = mat(Emissive3ParallaxDepth) - 0.5;
        float2 uv3 = float2(i.texcoord16().z - (tanView.x * depth3) * invViewLen,
                            (tanView.y * depth3) * invViewLen + i.texcoord16().w);
        float depth2 = mat(Emissive2ParallaxDepth) - 0.5;
        float2 uv2 = float2(i.texcoord16().x - (tanView.x * depth2) * invViewLen,
                            (tanView.y * depth2) * invViewLen + i.texcoord16().y);
        float depth1 = mat(Emissive1ParallaxDepth) - 0.5;
        float2 uv1 = float2(uv.emissive.x - (tanView.x * depth1) * invViewLen, (tanView.y * depth1) * invViewLen + uv.emissive.y);
        float row = 1.0 - d4Sample(tex93, i.texcoord17().xy).x * mat(ColorGradientV);
        float layer3 = d4Sample(tex203, uv3).x;
        float layer2 = d4Sample(tex202, uv2).x;
        float layer1 = d4Sample(tex201, uv1).x;
        float flow = mad(layer1, layer2, layer3);

        float3 albedoMap = d4Sample(albedo, uv.albedo).xyz;
        D4Dye dye = D4Dye(uv0.xy, d4Sample(tex54, uvDye).x, albedoMap, d4Sample(roughness, uv0.xy).x);
        float metalness = mat(UsesDyeOpacityPackedTexture) > 0.5 ? dye.tex.z : d4Sample(metal, uv.metal).x;

        D4ActorHitFlash hit = D4ActorHitFlash(flash, p);

        // The gradient over the dye.color albedo, the override on the mapped normal's rim, then
        // the hit flash, the wetness and the frost.
        float3 gradient = d4SampleWith(tex89, dissolveSampler, float2(flow, row)).xyz;
        float3 base = dye.over(albedoMap);
        float3 color = lerp(base, gradient, mat(AlbedoGradientMapLerp));
        float glowBefore = d4ActorRimGlow(normalize(nv), height);
        float4 over = d4ActorOverrideColor();
        color = lerp(color, over.xyz, over.w * glowBefore);
        float wet = d4ActorWetness();
        color = hit.over(color) * d4WetDarken(metalness, wet);
        float3 highlight = d4ActorHighlight(gDotV);
        float glow = d4ActorRimGlow(nvFrostedUnit, height);
        float3 lit = d4Highlighted(d4Frosted(color, frost), highlight);
        float edge = saturate((maskMap - 0.100000001) * 2.5);
        float coverage = (d4Sample(albedo, uv.albedo).w * i.color0().x) * mat(AlphaBrightnessGlobal);

        D4ActorSurface s;
        s.albedo = lerp(lit, over.xyz, over.w * glow);
        s.roughness = d4FrostedRoughness(d4WetRoughness(metalness, wet) * lerp(dye.roughness, 0.899999976, mask), frost);
        s.metal = d4FrostedMetal(metalness, frost);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = nvFrosted;
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         ((((edge * edge) * flow) * mat(EmissiveMultiplier)) * (3.0 - edge * 2.0) + glowBefore) +
                             hit.emission()) /
                         d4Exposure(tex151, exposureSampler) +
                     glow;
        s.visible = coverage >= d4DitherThreshold(i.position().xy);
        s.alpha = s.visible ? 1.0 : 0.0;
        return s;
    }
};
