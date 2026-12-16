// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The props' `*_masking_*` surfaces: the world-dyed surface dithered away by a
// mask, which goes into the alpha with the vertex fade.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

namespace diablo4::env
{
/// The world-dyed surface on @p S's sets; @p keep (0 or 1, from the dither's
/// noise) and the vertex fade weigh the alpha as EnvAlphaInfluence says.
Surface propMaskedSurface<S : IPropSets>(Interpolants i, float threshold, float keep)
{
    Surface s = dyedSurface<S>(i, threshold);
    float shown = s.coverage * keep;
    float alpha = saturate(mat(AlphaScalar) * s.alpha);
    s.emission = threshold <= 0.0 ? kGlowFloor : 0.0;
    s.alpha = lerp(shown, alpha * shown, mat(EnvAlphaInfluence)) * alpha;
    s.coverage = 1.0;
    return s;
}
} // namespace diablo4::env

/// `prop_def_gbuff_basic_masking_local_height`: the vertex's height mask
/// (LocalHeightMaskUvs' TEXCOORD9.x).
public struct EnvPropLocalHeightMask : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float noise = ditherNoise(i.position().xy);
        return env::propMaskedSurface<PropSetsAt7>(i, ditherThreshold(i.position().xy),
                                                i.texcoord9().x < noise ? 0.0 : 1.0);
    }
};

/// `prop_def_gbuff_basic_masking_boundingBox`: the box's height mask
/// (TEXCOORD7), the sets after it.
public struct EnvPropBoxMask : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        return env::propMaskedSurface<PropSetsAt8>(i, ditherThreshold(i.position().xy),
                                                env::boxHeightMask(i, ditherNoise(i.position().xy)));
    }
};
