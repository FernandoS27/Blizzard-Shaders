// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// A companion's surface through the druid's form swap (`companion_opaque_alphatest`'s
// dissolve permutation).

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// The druid's ramp (159, through the dissolve's sampler) and noise (160) cut the albedo's
/// alpha; the form override shows or hides it whole.
float companionDruidAlpha(float albedoAlpha, D4Interpolants i)
{
    float form = 0.0;
    if (mat(OverrideDruidForm) == 0.0)
    {
        float4 d = d4ActorDissolve();
        float2 uv = float2(d4BoundsAngle(i.texcoord7()), (1.5 - d4BoundsAt(i.texcoord7(), 2)) - d.y * 1.5);
        float4 ramp = d4SampleWith(tex159, dissolveSampler, uv);
        float noise = d4Sample(tex160, float2(i.texcoord8().x * 4.0, i.texcoord8().y * 0.5)).x;
        form = saturate(floor(ramp.y * 2.0 * (d.x == 0.0 ? 1.0 - ramp.x : ramp.x) - 1.0 + noise));
    }
    else if (mat(OverrideDruidForm) == 1.0)
    {
        form = 1.0;
    }
    float alpha = saturate(form * albedoAlpha);
    d4Clip(alpha - 0.25);
    return alpha;
}

public struct CompanionOpaqueDruid : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        D4ActorSurface s = CompanionOpaque.evaluate(i);
        s.alpha = companionDruidAlpha(s.alpha, i);
        return s;
    }
};
