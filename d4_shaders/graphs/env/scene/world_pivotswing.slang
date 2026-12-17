// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_basic_vertAnim_worldpivotswing`: EnvSceneNoHsv's surface,
// cut where the vertex animation's last interpolant says (its x past its y).

#include "prelude.slangh"
__include "graphs/env/scene/basic";

public struct EnvSceneWorldPivotSwing<S : IPropLayout> : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        Surface s = EnvSceneNoHsv<S>.evaluate(i);
        float2 cut = S.uvs(i).emissive;
        s.coverage = min(s.coverage, cut.x >= cut.y ? 0.0 : 1.0);
        return s;
    }
};
