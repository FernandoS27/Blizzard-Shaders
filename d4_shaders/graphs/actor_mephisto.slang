// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Mephisto's effect actor (`vfx_actor_unique_mephisto`): the monsters' emissive maps
// and vertex colour, without the hit flash, the blood or any coverage test.

implementing d4_shaders;

#define mat(name) D4_MAT_##name
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// Metal and AO in TEXCOORD12, the emissive map and albedo in 13, the emissive colour map
/// and the normal in 14.
public struct MephistoVfx : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);

        float3 n = d4UnpackNormal(d4Sample(normal, i.texcoord14().zw).xy);
        float3x3 tbn = i.tangentFrame();

        float3 v = normalize(normalize(-p));
        float gDotV = dot(v, normalize(g));

        float mask = d4Sample(tex86, mat(ZSwitchUVsetsEmissive) == 1.0 ? uv0.zw : uv0.xy).x;
        float emMap = d4ActorEmissiveMap(i.texcoord13().xy, gDotV);
        float3 emColor = d4ActorEmissiveColor(obj, i.texcoord14().xy, D4_MATTEX_EMISSIVE);
        float3 color = lerp(d4Sample(albedo, i.texcoord13().zw).xyz, emColor, mat(EmissiveColorLerp) * mask + emMap);

        float metalMap = d4Sample(metal, i.texcoord12().xy).x;
        float wet = d4ActorWetness();
        float3 vertexColor = mat(VertexColorInfluence) * (i.color0().xyz - 1.0) + 1.0;
        color = (mat(UseVertexColor) > 0.5 ? vertexColor * color : color) * d4WetDarken(metalMap, wet);
        float3 highlight = d4ActorHighlight(gDotV);
        float death = d4DeathDarken(mat(DeathDarkenDuration), d4Bloodiness());

        D4ActorSurface s;
        s.albedo = d4DarkenAndHighlight(color, death, highlight);
        s.roughness = d4Sample(roughness, uv0.xy).x * (wet * (metalMap * asfloat(0x3DAC0833u) + asfloat(0xBE8F5C2Au)) + 1.0);
        s.metal = d4BoostedMetal(metalMap);
        s.ao = mat(AOMultiplier) * d4Sample(ao, i.texcoord12().zw).x;
        s.viewNormal = mul(n, tbn);
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier)) /
                     d4Exposure(tex151, exposureSampler);
        s.visible = true;
        s.alpha = 1.0;
        return s;
    }
};
