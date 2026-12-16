// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The Hatred scenery (`scene_def_gbuff_hatred`, its flowing permutation): the
// Hatred props' emissive surface without their dissolve and hit flash.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

/// The scenery's sets: the flow at TEXCOORD7.xy, the maps at TEXCOORD9.xy, the
/// flicker at TEXCOORD10.xy.
public struct HatredLayoutScene : IHatredLayout
{
    static float2 mainUv(Interpolants i) { return i.texcoord9().xy; }
    static float2 dissolveUv(Interpolants i) { return i.texcoord9().xy; }
    static float2 flicker(Interpolants i) { return i.texcoord10().xy; }
    static float3 surfaceNormal(Interpolants i, float2 uv)
    {
        float2 flowUv = i.texcoord7().xy;
        float2 flow = sampleMap(tex88, flowUv).xy * 2.0 - 1.0;
        float t = scene::time() * mat(FlowmapSpeed);
        float phaseA = frac(t + 0.5), phaseB = frac(t);
        float2 offset = float2(-(flow.x * mat(Layer1FlowPower)), mat(Layer1FlowPower) * flow.y);
        float2 layerUv = flowUv * float2(mat(Layer1UScale), mat(Layer1VScale)) * mat(LayeredTiling1);
        float3 a = unpackNormal(sampleMap(tex47, layerUv + phaseA * offset).xy);
        float3 b = unpackNormal(sampleMap(tex47, phaseB * offset + layerUv).xy);
        float3 layer = lerp(b, a, abs((0.5 - phaseB) * 2.0));

        float3 n = unpackNormal(sampleMap(normal, uv).xy);
        float k = mat(EnvNormalBlendOverwriteStrength);
        float3 blended = normalize(float3((layer.xy + n.xy) - k * n.xy, k * (layer.z - n.z) + n.z));
        return lerp(n, blended, sampleMap(tex12, uv).x);
    }
}

public struct EnvSceneHatredFlow : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        typealias L = HatredLayoutScene;
        float2 uv = L.mainUv(i);
        float4 base = sampleMap(albedo, uv);
        float3 n = L.surfaceNormal(i, uv);

        float gDotV = dot(normalize(normalize(-i.viewPosition())), normalize(i.viewNormal()));
        float fresnel = actor::fresnel(gDotV, mat(FresnelDoubleSided), mat(FresnelPowerEmissive), mat(FresnelSlopeEmissive));
        float rim = 1.0;
        if (mat(FresnelContributionMethods) == FresnelContribution.Fresnel)
            rim = fresnel;
        else if (mat(FresnelContributionMethods) == FresnelContribution.Inverse)
            rim = 1.0 - fresnel;
        float2 flicker = L.flicker(i);
        float mask = sampleMap(tex86, uv).x * flicker.x * rim;
        mask = lerp(mask, mask * flicker.y, mat(EnvFlickerContribution));

        float3 c36 = mat(EmissiveColor).xyz, c37 = mat(EmissiveColor2).xyz;
        float3 color = base.rgb + saturate(mat(EmissiveColorContribution) * mask) *
                                      ((c37 - base.rgb) + (c36 - c37) * pow(rim, mat(FresnelColorGradientFactor)));
        color = saturate(color * mat(EnvAlbedoBrightness));
        color = helltideDesaturate(color);

        float glow = mat(EnvEmissiveMultiplier) * mask;
        glow = lerp(mat(EmissiveMultiplierNight), mat(EmissiveMultiplierDay), scene::wetness().x) * glow;
        float threshold = ditherThreshold(i.position().xy);
        glow = glow > kGlowFloor ? glow : (glow * kInvGlowFloor >= threshold ? kGlowFloor : 0.0);

        float metal = mat(EnvUseMetalnessTexture) > 0.5 ? mat(Metalness) * sampleMap(metal, uv).x : mat(Metalness);
        float cut = base.a * i.color0().x;

        Surface s;
        s.albedo = color;
        s.roughness = roughnessLerp(sampleMap(roughness, uv).x, mat(EnvRoughnessLerp));
        s.metal = boostedMetal(metal);
        s.ao = sampleMap(ao, uv).x;
        s.normal = n;
        s.emission = glow;
        s.coverage = cut;
        s.alpha = cut;
        return s;
    }
};
