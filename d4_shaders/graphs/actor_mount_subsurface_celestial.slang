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
        float mask = d4SmoothCurve(saturate(maskMap * 3.33333325));

        // The mask flattens the normal toward the surface's.
        float2 baseXy = d4Sample(normal, uv.normal).xy * 2.0 - 1.0;
        float baseZ = d4NormalZ(baseXy);
        float3 n = float3(baseXy.x - baseXy.x * mask, baseXy.y - baseXy.y * mask, (1.0 - baseZ) * mask + baseZ);
        float3x3 tbn = i.tangentFrame();
        float3 nv = mul(n, tbn);

        float ao = d4Sample(ao, uv.ao).x;
        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float gDotV = dot(v, normalize(g));
        float height = d4BoundsHeight(obj);

        // The three layers, each pushed along the view by its depth.
        float3 tanView = d4TangentView(-p, g, t);
        float invLenView = rsqrt(dot(tanView, tanView));
        float depth3 = mat(Emissive3ParallaxDepth) - 0.5;
        float2 uv3 = float2(i.texcoord16().z - (tanView.x * depth3) * invLenView,
                            (tanView.y * depth3) * invLenView + i.texcoord16().w);
        float depth2 = mat(Emissive2ParallaxDepth) - 0.5;
        float2 uv2 = float2(i.texcoord16().x - (tanView.x * depth2) * invLenView,
                            (tanView.y * depth2) * invLenView + i.texcoord16().y);
        float depth1 = mat(Emissive1ParallaxDepth) - 0.5;
        float2 uv1 = float2(uv.emissive.x - (tanView.x * depth1) * invLenView, (tanView.y * depth1) * invLenView + uv.emissive.y);
        float layer3 = d4Sample(tex203, uv3).x;
        float layer2 = d4Sample(tex202, uv2).x;
        float layer1 = d4Sample(tex201, uv1).x;

        // The dye: as the mount's.
        float3 albedoMap = d4Sample(albedo, uv.albedo).xyz;
        D4Dye dye = D4Dye(uv0.xy, d4Sample(tex54, uvDye).x, albedoMap, d4Sample(roughness, uv0.xy).x);
        float metalness = mat(UsesDyeOpacityPackedTexture) > 0.5 ? dye.tex.z : d4Sample(metal, uv.metal).x;

        float flow = mad(layer1, layer2, layer3);
        float3 emColor = d4SampleWith(tex89, dissolveSampler, float2(flow, 0.200000003)).xyz;

        float glow = d4ActorRimGlow(normalize(nv), height);
        float4 overrideColor = d4ActorOverrideColor();
        float3 base = dye.over(albedoMap);
        float3 color = lerp(base, emColor, mask);
        color = lerp(color, overrideColor.xyz, overrideColor.w * glow);
        float wet = d4ActorWetness();
        color = d4WetDarkenMonster(metalness, wet) * color;

        float subsurface = d4Sample(tex145, uv.subsurface).x;
        float frost = (d4FrostCoverFlat(vertexMask, obj, uv0.xy) * (1.0 - subsurface)) * d4ActorSurfaceState().y;
        color = d4Frosted(color, frost);
        float3 highlight = d4ActorHighlight(gDotV);
        float death = d4DeathDarken(mat(DeathDarkenDuration), d4Bloodiness());
        float edge = saturate((maskMap - 0.100000001) * 2.5);

        D4ActorSurface s;
        s.albedo = d4DarkenAndHighlight(color, death, highlight);
        s.roughness = d4WetRoughnessMonster(metalness, wet) * lerp(dye.roughness, 0.899999976, mask);
        s.metal = d4FrostedMetal(metalness, frost);
        s.ao = mat(AOMultiplier) * lerp(ao, 1.0, mask);
        s.viewNormal = nv;
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (((edge * edge) * flow) * mat(EmissiveMultiplier)) * (3.0 - edge * 2.0) + glow) /
                     d4Exposure(tex151, exposureSampler);
        s.visible = d4FadeKept(i);
        s.alpha = d4Sample(albedo, uv.albedo).w;
        return s;
    }
};
