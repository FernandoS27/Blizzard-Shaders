// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_basic_vertAnim_worldpivotswing`: EnvSceneNoHsv's surface,
// cut where the vertex animation's last interpolant says (its x past its y).

implementing d4_shaders;

public struct EnvSceneWorldPivotSwing<S : IPropSets> : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        D4Surface s = EnvSceneNoHsv<S>.evaluate(i);
        float4 cut = S.set2(i);
        s.coverage = min(s.coverage, cut.x >= cut.y ? 0.0 : 1.0);
        return s;
    }
};
