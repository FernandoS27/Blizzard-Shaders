// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// A companion's surface through the druid's form swap (`companion_opaque_alphatest`'s
// dissolve permutation).

#include "prelude.slangh"
__include "graphs/actor/companion/companion";

/// The druid's ramp (159, through the dissolve's sampler) and noise (160) cut the albedo's
/// alpha; the form override shows or hides it whole.
float companionDruidAlpha(float albedoAlpha, Interpolants i)
{
    float form = actor::druidForm(actor::shapeshiftRampMap, actor::shapeshiftNoiseMap, i);
    float alpha = saturate(form * albedoAlpha);
    portableClip(alpha - kAlphaCutoff);
    return alpha;
}

public struct CompanionOpaqueDruid : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        actor::Surface s = CompanionOpaque.evaluate(i);
        s.alpha = companionDruidAlpha(s.alpha, i);
        return s;
    }
};
