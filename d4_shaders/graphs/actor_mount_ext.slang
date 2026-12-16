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

        // Emission: the mask, the fresnel-weighted map and the colour.
        float2 uvEm = mat(ZSwitchUVsetsEmissive) == 1.0 ? uv0.zw : uv0.xy;
        float mask = d4Sample(tex86, uvEm).x;
        float emMap = d4ActorEmissiveMap(uv.emissive, gDotV);
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = d4ActorEmissiveColor(obj, uv.emissiveColor, D4_MATTEX_EMISSIVE);

        float glow = d4ActorRimGlow(normalize(nv), height);
        float4 over = d4ActorOverrideColor();
        float3 base = dye.over(albedoMap);
        float3 color = lerp(base, emColor, emLerp);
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
        s.roughness = d4WetRoughnessMonster(metalness, wet) * dye.roughness;
        s.metal = d4FrostedMetal(metalness, frost);
        s.ao = ao * mat(AOMultiplier);
        s.viewNormal = nv;
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier) + glow) /
                     d4Exposure(tex151, exposureSampler);
        s.visible = d4FadeKept(i);
        s.alpha = d4Sample(albedo, uv.albedo).w;
        return s;
    }
};
