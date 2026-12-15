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
        color = lerp(color, float3(0.267358005, 0.363604009, 0.388909996), f.frost);
        float3 highlight = d4HighlightColor() * exp2(log2(1.0 - f.gDotV) * mat(ChrHighlightFresnelPower));
        float3 nvf = mul(f.nf, f.tbn);
        float glow = d4ActorRimGlow(normalize(nvf), f.height);
        float4 over = d4ActorOverrideColor();
        float roughWet = rough * (f.wet * (f.metalness * 0.0840000138 - 0.280000031) + 1.0);
        float metalSat = saturate(f.metalness * 1.20000005);
        float em = (mat(EmissiveTextureMultiplier) * (f.mask + f.emMap)) * mat(EmissiveMultiplier);

        D4ActorSurface s;
        s.albedo = lerp(mad(0.25, highlight, lerp(color, mat(DeathDarkenMultiplier) * color, death)), over.xyz, over.w * glow);
        s.roughness = lerp(roughWet, 0.800000012, f.frost);
        s.metal = metalSat - metalSat * f.frost;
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
