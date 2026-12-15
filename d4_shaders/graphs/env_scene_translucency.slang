// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_translucency`: the sub-normalized props' surface on the
// scene's sets, passing light through in its translucency map's colour (or
// the map's luma on a flat colour) where that map is bright enough.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

public struct EnvSceneTranslucency : ID4TranslucentGraph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float4 uv01 = i.texcoord7(), uv23 = i.texcoord8(), uv45 = i.texcoord9();
        return d4VaSubSurface(i, uv23.xy, uv01.zw, uv23.zw, uv45.xy, uv45.zw, i.texcoord11().xy, uv01.xy,
                              i.texcoord10().zw);
    }

    public static float4 translucency(D4Surface s, D4Interpolants i)
    {
        float4 t = d4Sample(tex104, i.texcoord10().xy);
        float luma = d4LumaRec709(t.rgb);
        float3 tint = mat(ColorFromTranslucency) > 0.5 ? t.rgb : mat(TranslucencyColor).xyz * (luma * 3.0);
        bool on = (saturate(luma * 30.0) < 0.100000001 ? 0.0 : 1.0) > 0.5;
        return d4ThinTranslucency(on, tint * t.a);
    }
};
