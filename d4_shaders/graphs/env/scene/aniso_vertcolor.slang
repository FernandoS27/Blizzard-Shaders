// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_aniso_vertcolor`: the sub-normalized props' surface on the
// scene's sets, its flow painted in the vertex colour (COLOR0.xy along the
// tangent frame) and its strength the roughness; COLOR1 is the vertex fade.

#include "prelude.slangh"

/// The sub-normalized props' sets, one along (TEXCOORD8-11).
public struct AnisoVertColorLayout
{
    public static env::OwnUvs uvs(Interpolants i)
    {
        return env::subUvs(i.texcoord8(), i.texcoord9(), i.texcoord10(), i.texcoord11());
    }
};

public struct EnvSceneAnisoVertColor : IAnisoViewGraph
{
    public static Surface evaluate(Interpolants i)
    {
        Surface s = env::vaSubSurface(i, AnisoVertColorLayout.uvs(i));
        s.coverage = fadeKept(i) ? 1.0 : 0.0;
        return s;
    }
    public static float4 flow(Interpolants i)
    {
        env::OwnUvs uv = AnisoVertColorLayout.uvs(i);
        float4 tangent = i.viewTangent();
        float2 c = i.color0().xy;
        float strength = sampleMap(roughness, uv.pick(uv.roughness)).x;
        return float4(tangent.xyz * c.x + cross(i.viewNormal(), tangent.xyz) * (tangent.w * c.y), strength);
    }
};
