// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `monster_opaque_apparitions`' visible pass: `procgen_monster_opaque` as a fully rough
// ghost. The albedo is recoloured (ApparitionGhost), and the ghost's rim and noise stand
// where the emissive mask is.

#include "prelude.slangh"

__include "graphs/env/scene/apparition";

/// The vertex mask in TEXCOORD10, metal and AO in 11, albedo and the emissive map in 12,
/// the normal and the emissive colour in 13.
public struct MonsterLayoutApparition : IMonsterLayout
{
    public static MonsterUvs uvs(Interpolants i)
    {
        MonsterUvs u = (MonsterUvs)0;
        split(i.texcoord11(), u.maps.metal, u.maps.ao);
        split(i.texcoord12(), u.maps.albedo, u.maps.emissive);
        split(i.texcoord13(), u.maps.normal, u.maps.emissiveColor);
        return u;
    }
    static float vertexMask(Interpolants i) { return i.texcoord10().z; }
};

/// The plain front; the graph fills the mask from the ghost.
struct MonsterFrontApparition : IMonsterFront
{
    static float vertexMask(Interpolants i) { return MonsterLayoutApparition.vertexMask(i); }
    static float frost(float frost, MonsterUvs uv) { return MonsterFrontPlain.frost(frost, uv); }
    static float mask(Interpolants i) { return 0.0; }
};

public struct MonsterApparition : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        MonsterUvs uv = MonsterLayoutApparition.uvs(i);
        ApparitionGhost ghost = ApparitionGhost(ObjectLayout.objectPos(i).xyz, i.viewPosition(), i.viewNormal());
        MonsterOpaqueFront f = monsterFrontBare<MonsterFrontApparition>(i, uv);
        f.mask = ghost.glow();
        f.emLerp = mat(EmissiveColorLerp) * f.mask + f.emMap;
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::bloodiness());

        float3 base = ghost.over(sampleMap(albedo, uv.maps.albedo).rgb);
        bool skin = matOn(SkinEmissive);
        if (skin)
            base = lerp(base, mat(Color).xyz, mat(ColorLerp));
        float3 color = f.frost.albedo(monsterFlashWet(f, lerp(base, f.emColor, f.emLerp), i));
        float3 highlight = actor::highlight(f.gDotV);
        float3 nvf = mul(f.frostNormal, f.tbn);
        actor::Rim rim = actor::Rim(actor::rimGlow(normalize(nvf), f.height));
        float em = (mat(EmissiveTextureMultiplier) * (f.mask + f.emMap)) * mat(EmissiveMultiplier);

        actor::Surface s;
        s.albedo = rim.over(actor::darkenAndHighlight(color, death, highlight));
        s.roughness = 1.0;
        s.metal = f.frost.metal(f.metalness);
        s.ao = mat(AOMultiplier) * f.ao;
        s.viewNormal = nvf;
        s.emission = actor::emitted(highlight, (skin ? mat(EmissiveMin) * (1.0 - em) + em : em) +
                                    f.proximity * f.flashBoosted) + rim.glow;
        s.visible = true;
        s.alpha = 1.0;
        return s;
    }
};
