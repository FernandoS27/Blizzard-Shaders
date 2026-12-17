// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The rest of `scene_def_gbuff_emitAmbient`'s kin: no maps, rough and not metal,
// on the vertex normal.

#include "prelude.slangh"

/// The gradient's V, on TEXCOORD7.
struct AmbientGradLayout
{
    static float v(Interpolants i) { return i.texcoord7().y; }
};

/// `_grad`: colour and glow run from the first pair to the second along V, eased by `Power`.
public struct EnvSceneEmitAmbientGrad : IViewGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float t = pow(AmbientGradLayout.v(i), mat(Power));
        Surface s;
        s.albedo = (mat(Color2).xyz - mat(Color).xyz) * t + mat(Color).xyz;
        s.roughness = 1.0;
        s.metal = gbuffer::encodeMetal(0.0);
        s.ao = 1.0;
        s.normal = i.viewNormal();
        s.emission = (mat(Emissive2) - mat(Emissive)) * t + mat(Emissive);
        s.coverage = 1.0;
        s.alpha = 1.0;
        return s;
    }
};

/// `_Sun`: the sun's colour, glowing at 1; the alpha test compares the sun row's w.
public struct EnvSceneEmitAmbientSun : IViewGraph
{
    public static Surface evaluate(Interpolants i)
    {
        Surface s;
        s.albedo = scene::sunColor();
        s.roughness = 1.0;
        s.metal = gbuffer::encodeMetal(0.0);
        s.ao = 1.0;
        s.normal = i.viewNormal();
        s.emission = 1.0;
        s.coverage = 1.0;
        s.alpha = scene::sunAlpha();
        return s;
    }
};
