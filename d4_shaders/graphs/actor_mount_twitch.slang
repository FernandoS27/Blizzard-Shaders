// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `mount_opaque_twitch` and its alpha test: the mount surface without detail sets,
// its normal, albedo, emissive mask and roughness each blending their base sample
// toward one at TEXCOORD15's twitch UV (yz) by its weight (x), as the items' twitch.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// Metal and AO in TEXCOORD11, albedo and the normal in 12, the dye mask and the
/// emissive map in 13, the emissive colour map in 14.
public struct MountTwitch<O : IMountOpacity> : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 objectPos = i.texcoord7();
        float2 uv0 = i.texcoord8().xy;
        float4 uvA = i.texcoord11(), uvB = i.texcoord12(), uvC = i.texcoord13();
        float vertexMask = i.texcoord10().z;
        float w = i.texcoord15().x, iw = 1.0 - w;
        float2 tuv = i.texcoord15().yz;

        float3 n = unpackNormal(sampleMap(normal, tuv).xy) * w + unpackNormal(sampleMap(normal, uvB.zw).xy) * iw;

        float3x3 tbn = i.tangentFrame();
        float3 viewNormal = mul(n, tbn);

        float ao = sampleMap(ao, uvA.zw).x;
        float3 viewDir = normalize(-viewPos);
        float3 viewVec = normalize(viewDir);
        float gDotV = dot(viewVec, normalize(geomNormal));
        float height = actor::boundsHeight(objectPos);

        float4 albedoBase = sampleMap(albedo, uvB.xy);
        float3 albedoMap = sampleMap(albedo, tuv).xyz * w + albedoBase.xyz * iw;
        actor::Dye dye = actor::Dye(uv0, sampleMap(tex54, uvC.xy).x, albedoMap, sampleMap(roughness, tuv).x * w + sampleMap(roughness, uv0).x * iw);
        float metalness = mat(UsesDyeOpacityPackedTexture) > 0.5 ? dye.tex.z : sampleMap(metal, uvA.xy).x;

        float mask = sampleMap(tex86, tuv).x * w + sampleMap(tex86, uv0).x * iw;
        float emMap = actor::emissiveMap(uvC.zw, gDotV);
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = actor::emissiveColor(objectPos, i.texcoord14().xy, D4_MATTEX_EMISSIVE);

        float glow = actor::rimGlow(normalize(viewNormal), height);
        float4 over = actor::overrideColor();
        float3 base = dye.over(albedoMap);
        float3 color = lerp(base, emColor, emLerp);
        color = lerp(color, over.xyz, over.w * glow);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        color = actor::vertexColorTinted(color, i) * wet.darkening(metalness);

        actor::Frost frost = actor::Frost(actor::surfaceState().y * actor::frostCover(vertexMask, ao, objectPos, uv0));
        float3 frostNormal = frost.normal(n, objectPos);
        color = frost.albedo(color);
        float3 highlight = actor::highlight(gDotV);

        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::bloodiness());

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = frost.roughness(dye.roughness * wet.smoothing(metalness));
        s.metal = frost.metal(metalness);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = mul(frostNormal, tbn);
        s.emission = mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier) + glow) /
                     readExposure(tex151, exposureSampler);
        s.visible = fadeKept(i);
        s.alpha = O.alpha(albedoBase.w, i);
        return s;
    }
};
