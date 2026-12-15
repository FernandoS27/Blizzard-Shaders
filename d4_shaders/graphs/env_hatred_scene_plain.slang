// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The Hatred scenery's permutation without the flow (`scene_def_gbuff_hatred`
// with no flow map): EnvSceneHatredFlow's surface on the plain normal map.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// The maps at TEXCOORD8.xy, the flicker at TEXCOORD9.xy.
public struct HatredLayoutScenePlain : IHatredLayout
{
    static float2 mainUv(D4Interpolants i) { return i.texcoord8().xy; }
    static float2 dissolveUv(D4Interpolants i) { return i.texcoord8().xy; }
    static float2 flicker(D4Interpolants i) { return i.texcoord9().xy; }
    static float3 surfaceNormal(D4Interpolants i, float2 uv) { return d4UnpackNormal(d4Sample(normal, uv).xy); }
}

public struct EnvSceneHatredPlain : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        typealias L = HatredLayoutScenePlain;
        float2 uv = L.mainUv(i);
        float4 base = d4Sample(albedo, uv);
        float3 n = L.surfaceNormal(i, uv);

        float gDotV = dot(normalize(normalize(-i.viewPosition())), normalize(i.viewNormal()));
        float fresnel = d4ActorFresnel(gDotV, mat(FresnelDoubleSided), mat(FresnelPowerEmissive), mat(FresnelSlopeEmissive));
        float rim = 1.0;
        if (mat(FresnelContributionMethods) == 2.0)
            rim = fresnel;
        else if (mat(FresnelContributionMethods) == 1.0)
            rim = 1.0 - fresnel;
        float2 flicker = L.flicker(i);
        float mask = d4Sample(tex86, uv).x * flicker.x * rim;
        mask = lerp(mask, mask * flicker.y, mat(EnvFlickerContribution));

        float3 c36 = mat(EmissiveColor).xyz, c37 = mat(EmissiveColor2).xyz;
        float3 color = base.rgb + saturate(mat(EmissiveColorContribution) * mask) *
                                      ((c37 - base.rgb) + (c36 - c37) * pow(rim, mat(FresnelColorGradientFactor)));
        color = saturate(color * mat(EnvAlbedoBrightness));
        color = lerp(color, saturate(d4LumaRec709(color)), mat(EnvDoHelltideMods) * d4HelltideDesaturation());

        float glow = mat(EnvEmissiveMultiplier) * mask;
        glow = lerp(mat(EmissiveMultiplierNight), mat(EmissiveMultiplierDay), d4Wetness().x) * glow;
        float threshold = d4DitherThreshold(i.position().xy);
        glow = glow > 0.00499999989 ? glow : (glow * 200.0 >= threshold ? 0.00499999989 : 0.0);

        float metal = mat(EnvUseMetalnessTexture) > 0.5 ? mat(Metalness) * d4Sample(metal, uv).x : mat(Metalness);
        float cut = base.a * i.color0().x;

        D4Surface s;
        s.albedo = color;
        s.roughness = d4RoughnessLerp(d4Sample(roughness, uv).x, mat(EnvRoughnessLerp));
        s.metal = saturate(metal * 1.20000005);
        s.ao = d4Sample(ao, uv).x;
        s.normal = n;
        s.emission = glow;
        s.coverage = cut;
        s.alpha = cut;
        return s;
    }
};
