// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// EnvHatredDissolveWorld's kin, unexposed: the scene's
// (`scene_def_gbuff_hatred_dissolve_world`), whose run is only the instance's
// variation and that takes no hit flash, and `_sine`'s, whose run swings
// between the variation's bounds on a sine at the instance's own speed.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// How far a Hatred world dissolve has run, from the instance's @p set.
interface IHatredRun
{
    static float run(float4 set);
}

/// The variation and DissolveContribution alone.
public struct HatredRunVariation : IHatredRun
{
    static float run(float4 set)
    {
        return saturate(lerp(mat(DissolveVariationMin), mat(DissolveVariationMax), set.x) + mat(DissolveContribution));
    }
}

/// A sine at a speed between SineWithVarianceSpeedMin and Max, its first half
/// scaled by SineWithVarianceModifier, across the variation's bounds; or the
/// appearance's age.
public struct HatredRunSine : IHatredRun
{
    static float run(float4 set)
    {
        float a = lerp(mat(SineWithVarianceSpeedMin), mat(SineWithVarianceSpeedMax), set.x) *
                  (d4Time() + mat(EnvWorldSpaceVariationMultiplier) * set.x);
        float wave = sin(a);
        wave = lerp(wave, wave * mat(SineWithVarianceModifier), sin(a * 0.5) < 0.0 ? 0.0 : 1.0);
        return mat(DissolveAnimationMethod) == 1.0
                   ? lerp(mat(DissolveVariationMin), mat(DissolveVariationMax), wave * 0.5 + 0.5)
                   : saturate(d4AppearanceAge() * mat(Speed));
    }
}

/// EnvHatredDissolveWorld's surface with @p R's run, never exposed, no hit flash.
D4Surface d4HatredWorld<L : IHatredLayout, W : IHatredWorldSet, R : IHatredRun>(D4Interpolants i)
{
    float2 uv = L.mainUv(i);
    float4 base = d4Sample(albedo, uv);
    float3 n = L.surfaceNormal(i, uv);
    float4 set = W.at(i);

    float4 sphere = i.texcoord7();
    float4x4 m = d4InverseView();
    float3 translation = float3(m[0].w, m[1].w, m[2].w);
    float3 p = ((sphere.w - sphere.xyz) + translation + mul((float3x3)m, i.viewPosition())) / (sphere.w * 2.0);
    float along = saturate(abs(dot(p, float3(mat(EnvDirX), mat(EnvDirY), mat(EnvDirZ)))));

    float2 dissolveUv = L.dissolveUv(i);
    bool flip = mat(EnvFlipDirection) > 0.5;
    float directional = 1.0;
    if (mat(DissolveDirectionalMethods) == 1.0)
        directional = flip ? 1.0 - along : along;
    else if (mat(DissolveDirectionalMethods) == 2.0)
        directional = flip ? dissolveUv.y : 1.0 - dissolveUv.y;
    float value = directional * lerp(1.0, d4Sample(tex94, dissolveUv).x, mat(AlphaTextureDissolveContribution));
    float run = R.run(set);
    float progress = mat(EnvUseFadeIn) > 0.5 ? run : 1.0 - run;
    float edge = saturate(mat(DissolveEdgeHarshness) * (progress - value));

    float gDotV = dot(normalize(normalize(-i.viewPosition())), normalize(i.viewNormal()));
    float fresnel = d4ActorFresnel(gDotV, mat(FresnelDoubleSided), mat(FresnelPowerEmissive), mat(FresnelSlopeEmissive));
    float rim = 1.0;
    if (mat(FresnelContributionMethods) == 2.0)
        rim = fresnel;
    else if (mat(FresnelContributionMethods) == 1.0)
        rim = 1.0 - fresnel;
    float mask = d4Sample(tex86, uv).x * set.y * rim;
    mask = lerp(mask, mask * set.z, mat(EnvFlickerContribution));

    float3 c36 = mat(EmissiveColor).xyz, c38 = mat(EmissiveColor2).xyz;
    float3 color = base.rgb + saturate(mat(EmissiveColorContribution) * mask) *
                                  ((c38 - base.rgb) + (c36 - c38) * pow(rim, mat(FresnelColorGradientFactor)));
    float3 edgeColor = mat(AlphaDissolveEdgeColor).xyz;
    if (mat(DissolveEdgeColorMode) == 1.0)
    {
        float2 at = float2(1.0 - edge, mat(AlphaDissolveEdgeColorGradientV));
        float2 g = d4GradientScale();
        edgeColor = tex89.SampleGrad(gradientSampler, at, d4DdxCoarse(at) * g.x, d4DdyCoarse(at) * g.y).xyz;
    }
    bool edgeOn = mat(UseDissolveEdge) > 0.5;
    color = edgeOn ? lerp(edgeColor, color, edge) : color;
    color = saturate(color * mat(EnvAlbedoBrightness));
    color = lerp(color, saturate(d4LumaRec709(color)), mat(EnvDoHelltideMods) * d4HelltideDesaturation());

    float glow = mat(EnvEmissiveMultiplier) * mask;
    glow = edgeOn ? glow + mat(DissolveEmissiveIntensity) * (1.0 - edge) : glow;
    glow = lerp(mat(EmissiveMultiplierNight), mat(EmissiveMultiplierDay), d4Wetness().x) * glow;
    float threshold = d4DitherThreshold(i.position().xy);
    glow = glow > 0.00499999989 ? glow : (glow * 200.0 >= threshold ? 0.00499999989 : 0.0);

    float metal = mat(EnvUseMetalnessTexture) > 0.5 ? mat(Metalness) * d4Sample(metal, uv).x : mat(Metalness);

    D4Surface s;
    s.albedo = color;
    s.roughness = d4RoughnessLerp(d4Sample(roughness, uv).x, mat(EnvRoughnessLerp));
    s.metal = saturate(metal * 1.20000005);
    s.ao = d4Sample(ao, uv).x;
    s.normal = n;
    s.emission = glow;
    s.coverage = 1.0;
    s.alpha = d4DitherVisible(i, threshold) *
              saturate(((i.color0().x * 10.0) * base.a) * (value < progress ? 1.0 : 0.0));
    return s;
}

public struct EnvSceneHatredDissolveWorld<L : IHatredLayout, W : IHatredWorldSet> : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i) { return d4HatredWorld<L, W, HatredRunVariation>(i); }
};

public struct EnvHatredDissolveWorldSine<L : IHatredLayout, W : IHatredWorldSet> : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        D4Surface s = d4HatredWorld<L, W, HatredRunSine>(i);
        d4PropHitFlashOn(s, i);
        return s;
    }
};
