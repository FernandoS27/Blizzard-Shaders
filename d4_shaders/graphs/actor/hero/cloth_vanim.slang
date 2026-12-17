// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `hero_opaque_alphatest_cloth_vertAnim`: the heroes' fuzzy cloth (HeroCloth), its UV
// sets moved by the vertex animation's interpolants.

#include "prelude.slangh"

/// The AO in TEXCOORD17's zw beside the normal in 13's; the detail sets in 18, the third
/// set and the dye mask swapped in 19; the emissive map in 15's zw, its colour in 16's xy.
public struct HeroClothVertAnimLayout : IHeroVariant
{
    public override static HeroUvs uvs(Interpolants i)
    {
        HeroUvs uv = HeroUvs(i);
        uv.maps.normal = i.texcoord13().zw;
        uv.maps.emissive = i.texcoord15().zw;
        uv.maps.emissiveColor = i.texcoord16().xy;
        uv.maps.ao = i.texcoord17().zw;
        split(i.texcoord18(), uv.detail1, uv.detail2);
        split(i.texcoord19(), uv.dyeMask, uv.detail3);
        return uv;
    }
};
