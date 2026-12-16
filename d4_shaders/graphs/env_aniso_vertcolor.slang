// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_aniso_vertcolor`: the sub-normalized props' surface on the
// scene's sets, its flow painted in the vertex colour (COLOR0.xy along the
// tangent frame) and its strength the roughness; COLOR1 is the vertex fade.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

public struct EnvSceneAnisoVertColor : IAnisoViewGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float4 uv01 = i.texcoord8(), uv23 = i.texcoord9(), uv45 = i.texcoord10(), uv67 = i.texcoord11();
        Surface s = env::vaSubSurface(i, uv01.zw, uv23.xy, uv45.xy, uv23.zw, uv45.zw, uv67.zw, uv01.xy, uv67.xy);
        s.coverage = fadeKept(i) ? 1.0 : 0.0;
        return s;
    }
    public static float4 flow(Interpolants i)
    {
        float4 tangent = i.viewTangent();
        float2 c = i.color0().xy;
        float2 uv = mat(StandardTextureUVType) == UvSet.First ? i.texcoord8().zw : i.texcoord11().zw;
        float strength = sampleMap(roughness, uv).x;
        return float4(tangent.xyz * c.x + cross(i.viewNormal(), tangent.xyz) * (tangent.w * c.y), strength);
    }
};
