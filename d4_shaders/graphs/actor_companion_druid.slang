// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// A companion's surface through the druid's form swap (`companion_opaque_alphatest`'s
// dissolve permutation).

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

/// The druid's ramp (159, through the dissolve's sampler) and noise (160) cut the albedo's
/// alpha; the form override shows or hides it whole.
float companionDruidAlpha(float albedoAlpha, Interpolants i)
{
    float form = 0.0;
    if (mat(OverrideDruidForm) == DruidForm.Shapeshift)
    {
        float4 d = actor::dissolve();
        float2 uv = float2(actor::boundsAngle(i.texcoord7()), (1.5 - actor::boundsAt(i.texcoord7(), 2)) - d.y * 1.5);
        float4 ramp = sampleMapWith(tex159, dissolveSampler, uv);
        float noise = sampleMap(tex160, float2(i.texcoord8().x * 4.0, i.texcoord8().y * 0.5)).x;
        form = saturate(floor(ramp.y * 2.0 * (d.x == 0.0 ? 1.0 - ramp.x : ramp.x) - 1.0 + noise));
    }
    else if (mat(OverrideDruidForm) == DruidForm.Shown)
    {
        form = 1.0;
    }
    float alpha = saturate(form * albedoAlpha);
    portableClip(alpha - kAlphaCutoff);
    return alpha;
}

public struct CompanionOpaqueDruid : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        actor::Surface s = CompanionOpaque.evaluate(i);
        s.alpha = companionDruidAlpha(s.alpha, i);
        return s;
    }
};
