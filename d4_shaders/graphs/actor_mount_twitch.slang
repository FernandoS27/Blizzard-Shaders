// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `mount_opaque_twitch` and its alpha test: the mount surface without detail sets,
// its normal, albedo, emissive mask and roughness each blending their base sample
// toward one at TEXCOORD15's twitch UV (yz) by its weight (x), as the items' twitch.

implementing d4_shaders;

#define mat(name) D4_MAT_##name
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// Metal and AO in TEXCOORD11, albedo and the normal in 12, the dye mask and the
/// emissive map in 13, the emissive colour map in 14.
public struct MountTwitch<O : IMountOpacity> : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 obj = i.texcoord7();
        float2 uv0 = i.texcoord8().xy;
        float4 uvA = i.texcoord11(), uvB = i.texcoord12(), uvC = i.texcoord13();
        float vertexMask = i.texcoord10().z;
        float w = i.texcoord15().x, iw = 1.0 - w;
        float2 tuv = i.texcoord15().yz;

        float3 n = d4UnpackNormal(d4Sample(normal, tuv).xy) * w + d4UnpackNormal(d4Sample(normal, uvB.zw).xy) * iw;

        float3x3 tbn = i.tangentFrame();
        float3 nv = mul(n, tbn);

        float ao = d4Sample(ao, uvA.zw).x;
        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float gDotV = dot(v, normalize(g));
        float height = d4BoundsHeight(obj);

        float4 albedoBase = d4Sample(albedo, uvB.xy);
        float3 albedoMap = d4Sample(albedo, tuv).xyz * w + albedoBase.xyz * iw;
        D4Dye dye = D4Dye(uv0, d4Sample(tex54, uvC.xy).x, albedoMap, d4Sample(roughness, tuv).x * w + d4Sample(roughness, uv0).x * iw);
        float metalness = mat(UsesDyeOpacityPackedTexture) > 0.5 ? dye.tex.z : d4Sample(metal, uvA.xy).x;

        float mask = d4Sample(tex86, tuv).x * w + d4Sample(tex86, uv0).x * iw;
        float emMap = d4ActorEmissiveMap(uvC.zw, gDotV);
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = d4ActorEmissiveColor(obj, i.texcoord14().xy, D4_MATTEX_EMISSIVE);

        float glow = d4ActorRimGlow(normalize(nv), height);
        float4 over = d4ActorOverrideColor();
        float3 base = dye.over(albedoMap);
        float3 color = lerp(base, emColor, emLerp);
        color = lerp(color, over.xyz, over.w * glow);
        float wet = d4ActorWetness();
        color = d4VertexColorTinted(color, i) * d4WetDarken(metalness, wet);

        float frost = d4ActorSurfaceState().y * d4FrostCover(vertexMask, ao, obj, uv0);
        float3 nf = d4FrostNormal(n, frost, obj);
        color = d4Frosted(color, frost);
        float3 highlight = d4ActorHighlight(gDotV);

        float death = d4DeathDarken(mat(DeathDarkenDuration), d4Bloodiness());

        D4ActorSurface s;
        s.albedo = d4DarkenAndHighlight(color, death, highlight);
        s.roughness = d4FrostedRoughness(dye.roughness * d4WetRoughness(metalness, wet), frost);
        s.metal = d4FrostedMetal(metalness, frost);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = mul(nf, tbn);
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier) + glow) /
                     d4Exposure(tex151, exposureSampler);
        s.visible = d4FadeKept(i);
        s.alpha = O.alpha(albedoBase.w, i);
        return s;
    }
};
