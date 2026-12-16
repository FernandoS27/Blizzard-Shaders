// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Mephisto's effect actor (`vfx_actor_unique_mephisto`): the monsters' emissive maps
// and vertex colour, without the hit flash, the blood or any coverage test.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// Metal and AO in TEXCOORD12, the emissive map and albedo in 13, the emissive colour map
/// and the normal in 14.
public struct MephistoVfx : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 objectPos = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);

        float3 n = unpackNormal(sampleMap(normal, i.texcoord14().zw).xy);
        float3x3 tbn = i.tangentFrame();

        float3 viewVec = normalize(normalize(-viewPos));
        float gDotV = dot(viewVec, normalize(geomNormal));

        float mask = sampleMap(tex86, mat(ZSwitchUVsetsEmissive) == UvSet.Second ? uv0.zw : uv0.xy).x;
        float emMap = actor::emissiveMap(i.texcoord13().xy, gDotV);
        float3 emColor = actor::emissiveColor(objectPos, i.texcoord14().xy, D4_MATTEX_EMISSIVE);
        float3 color = lerp(sampleMap(albedo, i.texcoord13().zw).xyz, emColor, mat(EmissiveColorLerp) * mask + emMap);

        float metalMap = sampleMap(metal, i.texcoord12().xy).x;
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        float3 vertexColor = mat(VertexColorInfluence) * (i.color0().xyz - 1.0) + 1.0;
        color = (mat(UseVertexColor) > 0.5 ? vertexColor * color : color) * wet.darkening(metalMap);
        float3 highlight = actor::highlight(gDotV);
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::bloodiness());

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = sampleMap(roughness, uv0.xy).x * (wet.amount * (metalMap * asfloat(0x3DAC0833u) + asfloat(0xBE8F5C2Au)) + 1.0);
        s.metal = boostedMetal(metalMap);
        s.ao = mat(AOMultiplier) * sampleMap(ao, i.texcoord12().zw).x;
        s.viewNormal = mul(n, tbn);
        s.emission = mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier)) /
                     readExposure(tex151, exposureSampler);
        s.visible = true;
        s.alpha = 1.0;
        return s;
    }
};
