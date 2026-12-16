// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_gbuff_va_flat`: a flat fluid, no maps; its albedo's w is the
// emission's complement.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

public struct EnvPropVaFlat : IViewGraph
{
    public static Surface evaluate(Interpolants i)
    {
        Surface s;
        s.albedo = mat(FluidAlbedo).xyz;
        s.roughness = mat(FluidRoughness);
        s.metal = gbuffer::encodeMetal(mat(FluidMetalness));
        s.ao = 1.0;
        s.normal = i.viewNormal();
        s.emission = 1.0 - mat(FluidAlbedo).w;
        s.coverage = 1.0;
        s.alpha = 1.0;
        return s;
    }
};
