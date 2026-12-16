// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `hero_opaque_alphatest_cloth_vertAnim`: the heroes' fuzzy cloth (HeroCloth), its UV
// sets moved by the vertex animation's interpolants.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

/// The AO in TEXCOORD17's zw beside the normal in 13's; the detail sets in 18, the third
/// set and the dye mask swapped in 19; the emissive map in 15's zw, its colour in 16's xy.
public struct HeroClothVertAnimLayout : IHeroVariant
{
    public override static float4 aoNormalUvs(Interpolants i) { return float4(i.texcoord17().zw, i.texcoord13().zw); }
    public override static float4 detailUvs(Interpolants i) { return i.texcoord18(); }
    public override static float4 detailUvs2(Interpolants i) { return i.texcoord19().zwxy; }
    public override static float4 emissiveUvs(Interpolants i) { return float4(i.texcoord15().zw, i.texcoord16().xy); }
};
