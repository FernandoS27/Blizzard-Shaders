// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The mounts' glass (`mount_opaque_pbr_glass`): the mount's surface without detail maps,
// rim glow or override colour; the frost lays its ice normal over the map's.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// Metal and albedo in TEXCOORD12, AO and the normal in 13, the dye mask in 14's xy, the
/// emissive map in 14's zw, the emissive colour map's UV in 15's xy.
public struct MountGlass : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 objectPos = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float4 uvA = i.texcoord12(), uvB = i.texcoord13();
        float vertexMask = i.texcoord11().z;

        float3 n = unpackNormal(sampleMap(normal, uvB.zw).xy);
        float3x3 tbn = i.tangentFrame();

        float ao = sampleMap(ao, uvB.xy).x;
        float3 viewDir = normalize(-viewPos);
        float3 viewVec = normalize(viewDir);
        float gDotV = dot(viewVec, normalize(geomNormal));

        // The dye: as the hero's.
        float4 albedoTex = sampleMap(albedo, uvA.zw);
        actor::Dye dye = actor::Dye(uv0.xy, sampleMap(tex54, i.texcoord14().xy).x, albedoTex.xyz, sampleMap(roughness, uv0.xy).x);
        float metalness = mat(UsesDyeOpacityPackedTexture) > 0.5 ? dye.tex.z : sampleMap(metal, uvA.xy).x;

        // Emission: the mask, the fresnel-weighted map and the colour.
        float mask = sampleMap(tex86, mat(ZSwitchUVsetsEmissive) == UvSet.Second ? uv0.zw : uv0.xy).x;
        float emMap = actor::emissiveMap(i.texcoord14().zw, gDotV);
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = mat(EmissiveColorSource) == ColorSource.Texture ? HeroEmissiveMapped.color(i.texcoord15().xy, objectPos, i)
                                                         : mat(EmissiveColor).xyz;

        float3 base = dye.over(albedoTex.xyz);
        float3 color = lerp(base, emColor, emLerp);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        color = actor::vertexColorTinted(color, i) * wet.darkening(metalness);

        // Frost: as the hero's tint; its ice normal laid over the map's.
        actor::Frost frost = actor::Frost(actor::surfaceState().y * actor::frostCover(vertexMask, ao, objectPos, uv0.xy));
        float2 ice = actor::iceTexel(objectPos);
        float2 iceN = ice * 2.0 - 1.0;
        float3 iceNormal = float3(ice.x * 0.400000006 - 0.200000003, ice.y * 0.400000006 - 0.200000003,
                                  (normalZ(iceN) - 1.0) * 0.200000003 + 1.0);
        float3 nf = (iceNormal - n) * frost.cover + n;
        color = frost.albedo(color);
        float3 highlight = actor::highlight(gDotV);

        // Dead: darker over the darkening's duration, unless held off (row 59's x).
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::bloodiness());

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = frost.roughness(wet.smoothing(metalness) * dye.roughness);
        s.metal = frost.metal(metalness);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = mul(nf, tbn);
        s.emission = mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         HeroEmissiveMapped.term(mask, emMap, float4(0.0, 0.0, 0.0, 0.0))) /
                     readExposure(tex151, exposureSampler);
        s.visible = fadeKept(i);
        s.alpha = albedoTex.w;
        return s;
    }
};
