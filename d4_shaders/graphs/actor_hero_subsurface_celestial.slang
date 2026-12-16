// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The heroes' celestial subsurface (`hero_opaque_subsurface_celestial`): the mounts'
// three parallax-shifted layers through a gradient, laid on the albedo by a lerp, with the
// hero's frost, hit flash and override; the alpha dithered against the blue noise.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

/// Metal and AO in TEXCOORD12, albedo and the subsurface mask in 13, the normal and the dye
/// mask in 14, the translucency and the first layer in 15, the other two in 16; the
/// gradient's row mask in 17's xy.
public struct HeroLayoutSubsurfaceCelestial : IMonsterLayout
{
    public static MonsterUvs uvs(Interpolants i)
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

public struct HeroSubsurfaceCelestial : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        MonsterUvs uv = HeroLayoutSubsurfaceCelestial.uvs(i);
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 tangent = i.viewTangent();
        float4 objectPos = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float2 uvDye = i.texcoord14().zw;
        float vertexMask = i.texcoord11().z;

        float maskMap = sampleMap(tex86, mat(ZSwitchUVsetsEmissive) == UvSet.Second ? uv0.zw : uv0.xy).x;
        float mask = smoothCurve(saturate(maskMap * 3.33333325));
        float ao = lerp(sampleMap(ao, uv.ao).x, 1.0, mask);

        // The mask flattens the normal toward the surface's.
        float2 baseXy = sampleMap(normal, uv.normal).xy * 2.0 - 1.0;
        float baseZ = normalZ(baseXy);
        float3 n = float3(baseXy.x - baseXy.x * mask, baseXy.y - baseXy.y * mask, (1.0 - baseZ) * mask + baseZ);
        float3x3 tbn = i.tangentFrame();
        float3 viewNormal = mul(n, tbn);

        float3 viewDir = normalize(-viewPos);
        float3 viewVec = normalize(viewDir);
        float gDotV = dot(viewVec, normalize(geomNormal));
        float height = actor::boundsHeight(objectPos);

        float flash = actor::hitFlashFresnel(viewNormal, geomNormal, viewDir);

        // Frost: the hero's, on the mask's lifted AO.
        actor::Frost frost = actor::Frost(actor::surfaceState().y * actor::frostCover(vertexMask, ao, objectPos, uv0.xy));
        float3 nFrosted = frost.normal(n, objectPos);
        float3 nvFrosted = mul(nFrosted, tbn);
        float3 nvFrostedUnit = normalize(nvFrosted);

        // The three layers, each pushed along the view by its depth.
        float3 tanView = tangentView(-viewPos, geomNormal, tangent);
        float invViewLen = rsqrt(dot(tanView, tanView));
        float depth3 = mat(Emissive3ParallaxDepth) - 0.5;
        float2 uv3 = float2(i.texcoord16().z - (tanView.x * depth3) * invViewLen,
                            (tanView.y * depth3) * invViewLen + i.texcoord16().w);
        float depth2 = mat(Emissive2ParallaxDepth) - 0.5;
        float2 uv2 = float2(i.texcoord16().x - (tanView.x * depth2) * invViewLen,
                            (tanView.y * depth2) * invViewLen + i.texcoord16().y);
        float depth1 = mat(Emissive1ParallaxDepth) - 0.5;
        float2 uv1 = float2(uv.emissive.x - (tanView.x * depth1) * invViewLen, (tanView.y * depth1) * invViewLen + uv.emissive.y);
        float row = 1.0 - sampleMap(tex93, i.texcoord17().xy).x * mat(ColorGradientV);
        float layer3 = sampleMap(tex203, uv3).x;
        float layer2 = sampleMap(tex202, uv2).x;
        float layer1 = sampleMap(tex201, uv1).x;
        float flow = mad(layer1, layer2, layer3);

        float3 albedoMap = sampleMap(albedo, uv.albedo).xyz;
        actor::Dye dye = actor::Dye(uv0.xy, sampleMap(tex54, uvDye).x, albedoMap, sampleMap(roughness, uv0.xy).x);
        float metalness = mat(UsesDyeOpacityPackedTexture) > 0.5 ? dye.tex.z : sampleMap(metal, uv.metal).x;

        actor::HitFlash hit = actor::HitFlash(flash, viewPos);

        // The gradient over the dye.color albedo, the override on the mapped normal's rim, then
        // the hit flash, the wetness and the frost.
        float3 gradient = sampleMapWith(tex89, dissolveSampler, float2(flow, row)).xyz;
        float3 base = dye.over(albedoMap);
        float3 color = lerp(base, gradient, mat(AlbedoGradientMapLerp));
        float glowBefore = actor::rimGlow(normalize(viewNormal), height);
        float4 over = actor::overrideColor();
        color = lerp(color, over.xyz, over.w * glowBefore);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        color = hit.over(color) * wet.darkening(metalness);
        float3 highlight = actor::highlight(gDotV);
        float glow = actor::rimGlow(nvFrostedUnit, height);
        float3 lit = actor::highlighted(frost.albedo(color), highlight);
        float edge = saturate((maskMap - 0.100000001) * 2.5);
        float coverage = (sampleMap(albedo, uv.albedo).w * i.color0().x) * mat(AlphaBrightnessGlobal);

        actor::Surface s;
        s.albedo = lerp(lit, over.xyz, over.w * glow);
        s.roughness = frost.roughness(wet.smoothing(metalness) * lerp(dye.roughness, 0.899999976, mask));
        s.metal = frost.metal(metalness);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = nvFrosted;
        s.emission = mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         ((((edge * edge) * flow) * mat(EmissiveMultiplier)) * (3.0 - edge * 2.0) + glowBefore) +
                             hit.emission()) /
                         readExposure(tex151, exposureSampler) +
                     glow;
        s.visible = coverage >= ditherThreshold(i.position().xy);
        s.alpha = s.visible ? 1.0 : 0.0;
        return s;
    }
};
