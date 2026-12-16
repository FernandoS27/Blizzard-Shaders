// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_basic_fresnel`: the world-dyed props' surface glowing by a rim:
// the fresnel of the larger of the normal map read on the main set and on the
// map's own set, shaped by Fresnel in and out, inverted where Fresnel Inverse
// says, scaled by `value`.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

public struct EnvPropFresnelGlow : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float threshold = ditherThreshold(i.position().xy);
        Surface s = env::dyedSurface<PropSetsAt7>(i, threshold);
        float3 rimNormal = max(unpackNormal(sampleMap(normal, i.texcoord7().xy).xy), s.normal);
        float f = saturate(pow(abs(dot(normalize(-i.viewPosition()), tangentToView(rimNormal, i))), mat(FresnelPower)));
        float shaped = pow(1.0 - f, mat(FresnelOut)) * pow(f, mat(FresnelIn));
        float glow = saturate(mat(Value) * (mat(FresnelInverse) > 0.5 ? shaped : 1.0 - shaped));
        s.emission = ditheredGlow(glow, threshold);
        return s;
    }
};
