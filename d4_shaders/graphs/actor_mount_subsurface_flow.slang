// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The mounts' subsurface with a flowing glow (`mount_opaque_subsurface_emissiveFlow`): the
// mount subsurface, its emission two maps' product through a gradient under the mask,
// which also smooths the AO and roughens the surface.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// Laid out as MountLayoutSubsurface; the flow's two maps on TEXCOORD15's zw and 16's xy.
public struct MountSubsurfaceFlow : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        MonsterUvs uv = MountLayoutSubsurface.uvs(i);
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float2 uvDye = i.texcoord14().zw;
        float vertexMask = i.texcoord11().z;

        float3 n = d4UnpackNormal(d4Sample(normal, uv.normal).xy);
        float3x3 tbn = i.tangentFrame();
        float3 nv = mul(n, tbn);

        float ao = d4Sample(ao, uv.ao).x;
        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float gDotV = dot(v, normalize(g));
        float height = d4BoundsHeight(obj);

        // The dye: as the mount's.
        float3 albedoMap = d4Sample(albedo, uv.albedo).xyz;
        D4Dye dye = D4Dye(uv0.xy, d4Sample(tex54, uvDye).x, albedoMap, d4Sample(roughness, uv0.xy).x);
        float metalness = mat(UsesDyeOpacityPackedTexture) > 0.5 ? dye.tex.z : d4Sample(metal, uv.metal).x;

        // Emission: the flow (two maps' product) through the gradient, under the mask.
        float flow = d4Sample(tex201, uv.emissive).x * d4Sample(tex202, i.texcoord16().xy).x;
        float mask = d4Sample(tex86, mat(ZSwitchUVsetsEmissive) == 1.0 ? uv0.zw : uv0.xy).x;
        float3 emColor = d4SampleWith(tex89, dissolveSampler, float2(flow, 0.200000003)).xyz;

        float glow = d4ActorRimGlow(normalize(nv), height);
        float4 over = d4ActorOverrideColor();
        float3 base = dye.over(albedoMap);
        float3 color = lerp(base, emColor, mask * flow);
        color = lerp(color, over.xyz, over.w * glow);
        float wet = d4ActorWetness();
        color = d4WetDarkenMonster(metalness, wet) * color;

        float subsurface = d4Sample(tex145, uv.subsurface).x;
        float frost = (d4FrostCoverFlat(vertexMask, obj, uv0.xy) * (1.0 - subsurface)) * d4ActorSurfaceState().y;
        color = d4Frosted(color, frost);
        float3 highlight = d4ActorHighlight(gDotV);
        float death = d4DeathDarken(mat(DeathDarkenDuration), d4Bloodiness());

        D4ActorSurface s;
        s.albedo = d4DarkenAndHighlight(color, death, highlight);
        s.roughness = d4WetRoughnessMonster(metalness, wet) * lerp(dye.roughness, 0.899999976, mask);
        s.metal = d4FrostedMetal(metalness, frost);
        s.ao = mat(AOMultiplier) * lerp(ao, 1.0, mask);
        s.viewNormal = nv;
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         lerp(mat(EmissiveGradientMin), mat(EmissiveGradientMax), flow) * mask + glow) /
                     d4Exposure(tex151, exposureSampler);
        s.visible = d4FadeKept(i);
        s.alpha = d4Sample(albedo, uv.albedo).w;
        return s;
    }
};
