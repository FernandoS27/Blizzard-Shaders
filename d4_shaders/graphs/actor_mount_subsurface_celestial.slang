// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The mounts' celestial subsurface (`mount_opaque_subsurface_celestial`): the mount
// subsurface with three parallax-shifted emissive layers through a gradient, under a
// mask that also flattens the normal and smooths the AO and the roughness.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

/// Metal and albedo in TEXCOORD12, the subsurface mask and AO in 13, the normal and the
/// dye mask in 14, the translucency and the first emissive layer in 15, the other two in 16.
public struct MountLayoutSubsurfaceCelestial : IMonsterLayout
{
    public static MonsterUvs uvs(Interpolants i)
    {
        MonsterUvs uv = (MonsterUvs)0;
        uv.metal = i.texcoord12().xy;
        uv.albedo = i.texcoord12().zw;
        uv.subsurface = i.texcoord13().xy;
        uv.ao = i.texcoord13().zw;
        uv.normal = i.texcoord14().xy;
        uv.translucency = i.texcoord15().xy;
        uv.emissive = i.texcoord15().zw;
        uv.emissiveColor = i.texcoord16().xy;
        return uv;
    }
};

public struct MountSubsurfaceCelestial : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        MonsterUvs uv = MountLayoutSubsurfaceCelestial.uvs(i);
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 tangent = i.viewTangent();
        float4 objectPos = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float2 uvDye = i.texcoord14().zw;
        float vertexMask = i.texcoord11().z;

        float maskMap = sampleMap(tex86, mat(ZSwitchUVsetsEmissive) == UvSet.Second ? uv0.zw : uv0.xy).x;
        float mask = smoothCurve(saturate(maskMap * 3.33333325));

        // The mask flattens the normal toward the surface's.
        float2 baseXy = sampleMap(normal, uv.normal).xy * 2.0 - 1.0;
        float baseZ = normalZ(baseXy);
        float3 n = float3(baseXy.x - baseXy.x * mask, baseXy.y - baseXy.y * mask, (1.0 - baseZ) * mask + baseZ);
        float3x3 tbn = i.tangentFrame();
        float3 viewNormal = mul(n, tbn);

        float ao = sampleMap(ao, uv.ao).x;
        float3 viewDir = normalize(-viewPos);
        float3 viewVec = normalize(viewDir);
        float gDotV = dot(viewVec, normalize(geomNormal));
        float height = actor::boundsHeight(objectPos);

        // The three layers, each pushed along the view by its depth.
        float3 tanView = tangentView(-viewPos, geomNormal, tangent);
        float invLenView = rsqrt(dot(tanView, tanView));
        float depth3 = mat(Emissive3ParallaxDepth) - 0.5;
        float2 uv3 = float2(i.texcoord16().z - (tanView.x * depth3) * invLenView,
                            (tanView.y * depth3) * invLenView + i.texcoord16().w);
        float depth2 = mat(Emissive2ParallaxDepth) - 0.5;
        float2 uv2 = float2(i.texcoord16().x - (tanView.x * depth2) * invLenView,
                            (tanView.y * depth2) * invLenView + i.texcoord16().y);
        float depth1 = mat(Emissive1ParallaxDepth) - 0.5;
        float2 uv1 = float2(uv.emissive.x - (tanView.x * depth1) * invLenView, (tanView.y * depth1) * invLenView + uv.emissive.y);
        float layer3 = sampleMap(tex203, uv3).x;
        float layer2 = sampleMap(tex202, uv2).x;
        float layer1 = sampleMap(tex201, uv1).x;

        // The dye: as the mount's.
        float3 albedoMap = sampleMap(albedo, uv.albedo).xyz;
        actor::Dye dye = actor::Dye(uv0.xy, sampleMap(tex54, uvDye).x, albedoMap, sampleMap(roughness, uv0.xy).x);
        float metalness = mat(UsesDyeOpacityPackedTexture) > 0.5 ? dye.tex.z : sampleMap(metal, uv.metal).x;

        float flow = mad(layer1, layer2, layer3);
        float3 emColor = sampleMapWith(tex89, dissolveSampler, float2(flow, 0.200000003)).xyz;

        float glow = actor::rimGlow(normalize(viewNormal), height);
        float4 overrideColor = actor::overrideColor();
        float3 base = dye.over(albedoMap);
        float3 color = lerp(base, emColor, mask);
        color = lerp(color, overrideColor.xyz, overrideColor.w * glow);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Monster);
        color = wet.darkening(metalness) * color;

        float subsurface = sampleMap(tex145, uv.subsurface).x;
        actor::Frost frost = actor::Frost((actor::frostCoverFlat(vertexMask, objectPos, uv0.xy) * (1.0 - subsurface)) * actor::surfaceState().y);
        color = frost.albedo(color);
        float3 highlight = actor::highlight(gDotV);
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::bloodiness());
        float edge = saturate((maskMap - 0.100000001) * 2.5);

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = wet.smoothing(metalness) * lerp(dye.roughness, 0.899999976, mask);
        s.metal = frost.metal(metalness);
        s.ao = mat(AOMultiplier) * lerp(ao, 1.0, mask);
        s.viewNormal = viewNormal;
        s.emission = mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (((edge * edge) * flow) * mat(EmissiveMultiplier)) * (3.0 - edge * 2.0) + glow) /
                     readExposure(tex151, exposureSampler);
        s.visible = fadeKept(i);
        s.alpha = sampleMap(albedo, uv.albedo).w;
        return s;
    }
};
