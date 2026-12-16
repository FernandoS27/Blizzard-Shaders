// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The heroes' dithered iridescent cloth (`hero_opaque_cloth_iridescent_dithered`): the
// iridescent cloth without its flow map, its alpha against the frame's blue noise.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

/// `_iridescent` without the flow map: the emissive maps keep TEXCOORD16.
public struct HeroIridescentNoFlow : IHeroVariant
{
};

/// A cloth graph drawn without its anisotropy: the flow is never read.
public struct HeroClothNoAniso<G : actor::IAnisoGraph> : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i) { return G.evaluate(i); }
};
