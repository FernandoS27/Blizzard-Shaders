// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `procgen_monster_opaque`: `monster_opaque` with no blood and no dithered fade; the
// death darkening held by row 59's x.

#include "prelude.slangh"

public struct ProcgenMonster : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        MonsterUvs uv = MonsterLayoutOpaque.uvs(i);
        MonsterOpaqueFront f = monsterFrontBare<MonsterFrontPlain>(i, uv);
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::bloodiness());

        float rough = sampleMap(roughness, actor::PixelLayout.uv0(i).xy).x;
        float3 base = sampleMap(albedo, uv.maps.albedo).xyz;
        bool skin = matOn(SkinEmissive);
        if (skin)
            base = lerp(base, mat(Color).xyz, mat(ColorLerp));
        float3 color = lerp(base, f.emColor, f.emLerp);
        color = monsterFlashWet(f, color, i);
        color = f.frost.albedo(color);
        float3 highlight = actor::highlight(f.gDotV);
        float3 nvf = mul(f.frostNormal, f.tbn);
        actor::Rim rim = actor::Rim(actor::rimGlow(normalize(nvf), f.height));
        float roughWet = rough * f.wet.smoothing(f.metalness);
        float em = (mat(EmissiveTextureMultiplier) * (f.mask + f.emMap)) * mat(EmissiveMultiplier);

        actor::Surface s;
        s.albedo = rim.over(actor::darkenAndHighlight(color, death, highlight));
        s.roughness = f.frost.roughness(roughWet);
        s.metal = f.frost.metal(f.metalness);
        s.ao = mat(AOMultiplier) * f.ao;
        s.viewNormal = nvf;
        s.emission = actor::emitted(highlight, (skin ? mat(EmissiveMin) * (1.0 - em) + em : em) + f.proximity *
                                    f.flashBoosted) + rim.glow;
        s.visible = true;
        s.alpha = 1.0;
        return s;
    }
};
