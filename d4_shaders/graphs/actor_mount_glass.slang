// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The mounts' glass (`mount_opaque_pbr_glass`): the mount's surface without detail maps,
// rim glow or override colour; the frost lays its ice normal over the map's.

implementing d4_shaders;

#define mat(name) D4_MAT_##name
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// Metal and albedo in TEXCOORD12, AO and the normal in 13, the dye mask in 14's xy, the
/// emissive map in 14's zw, the emissive colour map's UV in 15's xy.
public struct MountGlass : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float4 uvA = i.texcoord12(), uvB = i.texcoord13();
        float vertexMask = i.texcoord11().z;

        float3 n = d4UnpackNormal(d4Sample(normal, uvB.zw).xy);
        float3x3 tbn = i.tangentFrame();

        float ao = d4Sample(ao, uvB.xy).x;
        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float gDotV = dot(v, normalize(g));

        // The dye: as the hero's.
        float4 albedoTex = d4Sample(albedo, uvA.zw);
        D4Dye dye = D4Dye(uv0.xy, d4Sample(tex54, i.texcoord14().xy).x, albedoTex.xyz, d4Sample(roughness, uv0.xy).x);
        float metalness = mat(UsesDyeOpacityPackedTexture) > 0.5 ? dye.tex.z : d4Sample(metal, uvA.xy).x;

        // Emission: the mask, the fresnel-weighted map and the colour.
        float mask = d4Sample(tex86, mat(ZSwitchUVsetsEmissive) == 1.0 ? uv0.zw : uv0.xy).x;
        float emMap = d4ActorEmissiveMap(i.texcoord14().zw, gDotV);
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = mat(EmissiveColorSource) == 1.0 ? HeroEmissiveMapped.color(i.texcoord15().xy, obj, i)
                                                         : mat(EmissiveColor).xyz;

        float3 base = dye.over(albedoTex.xyz);
        float3 color = lerp(base, emColor, emLerp);
        float wet = d4ActorWetness();
        color = d4VertexColorTinted(color, i) * d4WetDarken(metalness, wet);

        // Frost: as the hero's tint; its ice normal laid over the map's.
        float frost = d4ActorSurfaceState().y * d4FrostCover(vertexMask, ao, obj, uv0.xy);
        float2 ice = d4IceTexel(obj);
        float2 iceN = ice * 2.0 - 1.0;
        float3 iceNormal = float3(ice.x * 0.400000006 - 0.200000003, ice.y * 0.400000006 - 0.200000003,
                                  (d4NormalZ(iceN) - 1.0) * 0.200000003 + 1.0);
        float3 nf = (iceNormal - n) * frost + n;
        color = d4Frosted(color, frost);
        float3 highlight = d4ActorHighlight(gDotV);

        // Dead: darker over the darkening's duration, unless held off (row 59's x).
        float death = d4DeathDarken(mat(DeathDarkenDuration), d4Bloodiness());

        D4ActorSurface s;
        s.albedo = d4DarkenAndHighlight(color, death, highlight);
        s.roughness = d4FrostedRoughness(d4WetRoughness(metalness, wet) * dye.roughness, frost);
        s.metal = d4FrostedMetal(metalness, frost);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = mul(nf, tbn);
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         HeroEmissiveMapped.term(mask, emMap, float4(0.0, 0.0, 0.0, 0.0))) /
                     d4Exposure(tex151, exposureSampler);
        s.visible = d4FadeKept(i);
        s.alpha = albedoTex.w;
        return s;
    }
};
