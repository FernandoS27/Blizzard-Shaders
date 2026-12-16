// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The Hatred props' dissolve (`prop_def_gbuff_hatred_dissolve`): an emissive
// surface whose glow rides a fresnel and the vertex flicker, cut away by a
// dissolve with a glowing edge, its alpha eaten by the blue noise.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

/// Where a Hatred variant keeps its maps, its dissolve map, its flicker and
/// its normal.
interface IHatredLayout
{
    static float2 mainUv(Interpolants i);
    /// The dissolve map's UV: the main set's other half, by zSwitchUVsetsUVDissolve.
    static float2 dissolveUv(Interpolants i);
    /// The vertex flicker: the glow's scale and its flickered scale.
    static float2 flicker(Interpolants i);
    static float3 surfaceNormal(Interpolants i, float2 uv);
}

/// The plain variant: every map at TEXCOORD9.zw.
public struct HatredLayoutPlain : IHatredLayout
{
    static float2 mainUv(Interpolants i) { return i.texcoord9().zw; }
    static float2 dissolveUv(Interpolants i)
    {
        return mat(ZSwitchUVsetsUVDissolve) == UvSet.Second ? i.texcoord9().xy : i.texcoord10().xy;
    }
    static float2 flicker(Interpolants i) { return i.texcoord11().xy; }
    static float3 surfaceNormal(Interpolants i, float2 uv) { return unpackNormal(sampleMap(normal, uv).xy); }
}

/// The flowing variant: the maps at TEXCOORD10.zw, and a detail normal (tex47)
/// that a flow map (tex88) drags along in two phases, laid over the normal
/// where tex12 says.
public struct HatredLayoutFlow : IHatredLayout
{
    static float2 mainUv(Interpolants i) { return i.texcoord10().zw; }
    static float2 dissolveUv(Interpolants i)
    {
        return mat(ZSwitchUVsetsUVDissolve) == UvSet.Second ? i.texcoord10().xy : i.texcoord11().xy;
    }
    static float2 flicker(Interpolants i) { return i.texcoord12().xy; }
    static float3 surfaceNormal(Interpolants i, float2 uv)
    {
        float2 flowUv = i.texcoord8().xy;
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

public struct EnvHatredDissolve<L : IHatredLayout> : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float2 uv = L.mainUv(i);
        float4 base = sampleMap(albedo, uv);
        float3 n = L.surfaceNormal(i, uv);

        // The dissolve: the map, weighted by a direction (the bounds' axis or
        // the map's V), against how far it has run.
        float2 dissolveUv = L.dissolveUv(i);
        bool flip = mat(EnvFlipDirection) > 0.5;
        float along = env::dissolveDirection(i);
        float directional = 1.0;
        if (mat(DissolveDirectionalMethods) == DissolveDirection.Axis)
            directional = flip ? 1.0 - along : along;
        else if (mat(DissolveDirectionalMethods) == DissolveDirection.UvDown)
            directional = flip ? dissolveUv.y : 1.0 - dissolveUv.y;
        float value = directional * lerp(1.0, sampleMap(tex94, dissolveUv).x, mat(AlphaTextureDissolveContribution));
        float run = mat(DissolveAnimationMethod) == DissolveDriver.Value ? mat(DissolveContribution)
                                                         : saturate(appearance::age() * mat(Speed));
        float progress = mat(EnvUseFadeIn) > 0.5 ? run : 1.0 - run;
        float edge = saturate(mat(DissolveEdgeHarshness) * (progress - value));

        // The glow's mask: the emissive map, the vertex flicker and the rim
        // (FresnelContributionMethods 2 the rim, 1 its inverse).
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

        // The colour: the albedo towards the emissive colours (the second
        // where the rim is weak), then the edge's colour.
        float3 c36 = mat(EmissiveColor).xyz, c38 = mat(EmissiveColor2).xyz;
        float3 color = base.rgb + saturate(mat(EmissiveColorContribution) * mask) *
                                      ((c38 - base.rgb) + (c36 - c38) * pow(rim, mat(FresnelColorGradientFactor)));
        float3 edgeColor = env::dissolveEdgeColor(edge);
        bool edgeOn = mat(UseDissolveEdge) > 0.5;
        color = edgeOn ? lerp(edgeColor, color, edge) : color;
        color = saturate(color * mat(EnvAlbedoBrightness));
        color = helltideDesaturate(color);

        // The glow, day or night, the edge's added; its faint values dithered.
        float glow = mat(EnvEmissiveMultiplier) * mask;
        glow = edgeOn ? glow + mat(DissolveEmissiveIntensity) * (1.0 - edge) : glow;
        glow = lerp(mat(EmissiveMultiplierNight), mat(EmissiveMultiplierDay), scene::wetness().x) * glow;
        float threshold = ditherThreshold(i.position().xy);
        glow = glow > kGlowFloor ? glow : (glow * kInvGlowFloor >= threshold ? kGlowFloor : 0.0);

        float metal = mat(EnvUseMetalnessTexture) > 0.5 ? mat(Metalness) * sampleMap(metal, uv).x : mat(Metalness);
        float fade = saturate(base.a * i.color0().x + blueNoiseAlphaCut(ditherNoise(i.position().xy)));

        Surface s;
        s.albedo = color;
        s.roughness = roughnessLerp(sampleMap(roughness, uv).x, mat(EnvRoughnessLerp));
        s.metal = boostedMetal(metal);
        s.ao = sampleMap(ao, uv).x;
        s.normal = n;
        s.emission = mat(ENVEmissiveExposureCompensation) > 0.5 ? env::unexposed(glow) : glow;
        s.coverage = 1.0;
        s.alpha = ditherVisible(i, threshold) * saturate((value < progress ? 10.0 : 0.0) * fade);
        env::propHitFlashOn(s, i);
        return s;
    }
};
