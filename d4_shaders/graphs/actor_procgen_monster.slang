// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `procgen_monster_opaque`: `monster_opaque` with no blood and no dithered fade; the
// death darkening held by row 59's x.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

public struct ProcgenMonster : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        MonsterUvs uv = MonsterLayoutOpaque.uvs(i);
        MonsterOpaqueFront f = monsterFrontBare<MonsterFrontPlain>(i, uv);
        float death = d4DeathDarken(mat(DeathDarkenDuration), d4Bloodiness());

        float rough = d4Sample(roughness, i.texcoord8().xy).x;
        float3 base = d4Sample(albedo, uv.albedo).xyz;
        bool skin = mat(SkinEmissive) > 0.5;
        if (skin)
            base = lerp(base, mat(Color).xyz, mat(ColorLerp));
        float3 color = lerp(base, f.emColor, f.emLerp);
        color = monsterFlashWet(f, color, i);
        color = d4Frosted(color, f.frost);
        float3 highlight = d4ActorHighlight(f.gDotV);
        float3 nvf = mul(f.nf, f.tbn);
        float glow = d4ActorRimGlow(normalize(nvf), f.height);
        float4 over = d4ActorOverrideColor();
        float roughWet = rough * d4WetRoughness(f.metalness, f.wet);
        float em = (mat(EmissiveTextureMultiplier) * (f.mask + f.emMap)) * mat(EmissiveMultiplier);

        D4ActorSurface s;
        s.albedo = lerp(d4DarkenAndHighlight(color, death, highlight), over.xyz, over.w * glow);
        s.roughness = d4FrostedRoughness(roughWet, f.frost);
        s.metal = d4FrostedMetal(f.metalness, f.frost);
        s.ao = mat(AOMultiplier) * f.ao;
        s.viewNormal = nvf;
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (skin ? mat(EmissiveMin) * (1.0 - em) + em : em) + f.proximity * f.flashBoosted) /
                         d4Exposure(tex151, exposureSampler) +
                     glow;
        s.visible = true;
        s.alpha = 1.0;
        return s;
    }
};
