// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `mount_opaque_subsurface_parallax`: the mount's subsurface with its normal, albedo,
// metal and emissive mask read at a parallax offset by a height map.

implementing d4_shaders;

#define mat(name) D4_MAT_##name
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// AO and the subsurface mask in TEXCOORD11, the height map and the dye mask in 12, the
/// translucency and the emissive map in 13, the emissive colour and the roughness in 14.
public struct MountLayoutSubsurfaceParallax : IMonsterLayout
{
    public static MonsterUvs uvs(D4Interpolants i)
    {
        MonsterUvs u = (MonsterUvs)0;
        u.subsurface = i.texcoord11().zw;
        u.ao = i.texcoord11().xy;
        u.translucency = i.texcoord13().xy;
        u.emissive = i.texcoord13().zw;
        u.emissiveColor = i.texcoord14().xy;
        return u;
    }
};

/// MountSubsurface at the parallaxed UV.
public struct MountSubsurfaceParallax : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        MonsterUvs uv = MountLayoutSubsurfaceParallax.uvs(i);
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 t = i.viewTangent();
        float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float2 uvDye = i.texcoord12().zw;
        float vertexMask = i.texcoord10().z;

        // The height map (TEXCOORD12's xy) offsets the maps along the tangent-space view.
        float height = d4Sample(tex87, i.texcoord12().xy).x;
        float3 bitangent = cross(g, t.xyz) * t.w;
        float3 vt = -p;
        float3 tv = d4TangentView(vt, g, t);
        float r = rsqrt(dot(tv, tv));
        float2 uvP = float2(i.texcoord12().x - (tv.x * height) * r, (tv.y * height) * r + i.texcoord12().y);

        float3 n = d4UnpackNormal(d4Sample(normal, uvP).xy);
        float3x3 tbn = float3x3(t.xyz, bitangent, g);
        float3 nv = mul(n, tbn);

        float ao = d4Sample(ao, uv.ao).x;
        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float gDotV = dot(v, normalize(g));
        float boundsHeight = d4BoundsHeight(obj);

        // The dye: as the mount's.
        float3 albedoMap = d4Sample(albedo, uvP).xyz;
        D4Dye dye = D4Dye(uv0.xy, d4Sample(tex54, uvDye).x, albedoMap, d4Sample(roughness, i.texcoord14().zw).x);
        float metalness = mat(UsesDyeOpacityPackedTexture) > 0.5 ? dye.tex.z : d4Sample(metal, uvP).x;

        // Emission: the mask, the fresnel-weighted map and the colour.
        float mask = d4Sample(tex86, uvP).x;
        float emMap = d4ActorEmissiveMap(uv.emissive, gDotV);
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = d4ActorEmissiveColor(obj, uv.emissiveColor, D4_MATTEX_EMISSIVE);

        float glow = d4ActorRimGlow(normalize(nv), boundsHeight);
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
        s.alpha = d4Sample(albedo, uvP).w;
        return s;
    }
};
