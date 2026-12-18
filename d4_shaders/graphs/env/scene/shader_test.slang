// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `aaikman_shaderTest` (layer 22): EnvIgcDebug's flat surface coloured by the world's up axis in
// view space (the view's third column), laid over the G-buffer whole.

#include "prelude.slangh"

public struct EnvShaderTest : IViewGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float4x4 view = scene::view();
        Surface s;
        s.albedo = float3(view[0].z, view[1].z, view[2].z);
        s.roughness = 1.0;
        s.metal = gbuffer::encodeMetal(0.0);
        s.ao = 1.0;
        s.normal = i.viewNormal();
        s.emission = 0.0;
        s.coverage = 1.0;
        s.alpha = 1.0;
        return s;
    }
};
