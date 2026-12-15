// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_aniso_vertcolor`: the sub-normalized props' surface on the
// scene's sets, its flow painted in the vertex colour (COLOR0.xy along the
// tangent frame) and its strength the roughness; COLOR1 is the vertex fade.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

public struct EnvSceneAnisoVertColor : ID4AnisoViewGraph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float4 uv01 = i.texcoord8(), uv23 = i.texcoord9(), uv45 = i.texcoord10(), uv67 = i.texcoord11();
        D4Surface s = d4VaSubSurface(i, uv01.zw, uv23.xy, uv45.xy, uv23.zw, uv45.zw, uv67.zw, uv01.xy, uv67.xy);
        s.coverage = i.color1().x >= d4DitherThreshold(i.position().xy) ? 1.0 : 0.0;
        return s;
    }
    public static float4 flow(D4Interpolants i)
    {
        float4 t = i.viewTangent();
        float2 c = i.color0().xy;
        float2 uv = mat(StandardTextureUVType) == 0.0 ? i.texcoord8().zw : i.texcoord11().zw;
        float strength = d4Sample(roughness, uv).x;
        return float4(t.xyz * c.x + cross(i.viewNormal(), t.xyz) * (t.w * c.y), strength);
    }
};
