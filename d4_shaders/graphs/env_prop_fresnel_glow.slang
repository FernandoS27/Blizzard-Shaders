// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_basic_fresnel`: the world-dyed props' surface glowing by a rim:
// the fresnel of the larger of the normal map read on the main set and on the
// map's own set, shaped by Fresnel in and out, inverted where Fresnel Inverse
// says, scaled by `value`.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

public struct EnvPropFresnelGlow : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float threshold = d4DitherThreshold(i.position().xy);
        D4Surface s = d4DyedSurface<PropSetsAt7>(i, threshold);
        float3 rimNormal = max(d4UnpackNormal(d4Sample(normal, i.texcoord7().xy).xy), s.normal);
        float f = saturate(pow(abs(dot(normalize(-i.viewPosition()), d4TangentToView(rimNormal, i))), mat(FresnelPower)));
        float shaped = pow(1.0 - f, mat(FresnelOut)) * pow(f, mat(FresnelIn));
        float glow = saturate(mat(Value) * (mat(FresnelInverse) > 0.5 ? shaped : 1.0 - shaped));
        s.emission = glow > 0.00499999989 ? glow : (glow * 200.0 >= threshold ? 0.00499999989 : 0.0);
        return s;
    }
};
