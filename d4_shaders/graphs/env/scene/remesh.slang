// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `Remesh`: the distant stand-in baked from a level's props.

#include "prelude.slangh"

/// An albedo and a full tangent-space normal (id 11, all three channels), the
/// albedo darkened by the weather. No material values: rough, bare and lit.
/// The remeshes' one map set.
struct RemeshLayout
{
    static float2 albedo(Interpolants i) { return i.texcoord7().xy; }
};

public struct EnvRemesh : IGraph
{
    /// How much the scene's wetness darkens the albedo.
    static const float kWetDarkening = -0.100000024;

    public static Surface evaluate(Interpolants i)
    {
        float2 uv = RemeshLayout.albedo(i);
        float4 base = sampleMap(albedo, uv);

        Surface s;
        s.albedo = base.rgb * kWetDarkening * scene::wetness() + base.rgb;
        s.roughness = 1.0;
        s.metal = 0.0;
        s.ao = 1.0;
        s.normal = toSigned(sampleMap(env::remeshNormalMap, uv).xyz);
        s.emission = 0.0;
        s.coverage = 1.0;
        s.alpha = base.a;
        return s;
    }
};
