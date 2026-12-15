// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The props' `*_masking_*` surfaces: the world-dyed surface dithered away by a
// mask, which goes into the alpha with the vertex fade.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// The world-dyed surface on @p S's sets; @p keep (0 or 1, from the dither's
/// noise) and the vertex fade weigh the alpha as EnvAlphaInfluence says.
D4Surface d4PropMaskedSurface<S : IPropSets>(D4Interpolants i, float threshold, float keep)
{
    D4Surface s = d4DyedSurface<S>(i, threshold);
    float shown = s.coverage * keep;
    float alpha = saturate(mat(AlphaScalar) * s.alpha);
    s.emission = threshold <= 0.0 ? 0.00499999989 : 0.0;
    s.alpha = lerp(shown, alpha * shown, mat(EnvAlphaInfluence)) * alpha;
    s.coverage = 1.0;
    return s;
}

/// `prop_def_gbuff_basic_masking_local_height`: the vertex's height mask
/// (LocalHeightMaskUvs' TEXCOORD9.x).
public struct EnvPropLocalHeightMask : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float noise = d4DitherNoise(i.position().xy);
        return d4PropMaskedSurface<PropSetsAt7>(i, d4DitherThreshold(i.position().xy),
                                                i.texcoord9().x < noise ? 0.0 : 1.0);
    }
};

/// `prop_def_gbuff_basic_masking_boundingBox`: the box's height mask
/// (TEXCOORD7), the sets after it.
public struct EnvPropBoxMask : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        return d4PropMaskedSurface<PropSetsAt8>(i, d4DitherThreshold(i.position().xy),
                                                d4BoxHeightMask(i, d4DitherNoise(i.position().xy)));
    }
};
