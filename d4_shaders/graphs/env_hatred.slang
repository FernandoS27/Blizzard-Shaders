// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The Hatred props' dissolve (`prop_def_gbuff_hatred_dissolve`): an emissive
// surface whose glow rides a fresnel and the vertex flicker, cut away by a
// dissolve with a glowing edge, its alpha eaten by the blue noise.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// Where a Hatred variant keeps its maps, its dissolve map, its flicker and
/// its normal.
interface IHatredLayout
{
    static float2 mainUv(D4Interpolants i);
    /// The dissolve map's UV: the main set's other half, by zSwitchUVsetsUVDissolve.
    static float2 dissolveUv(D4Interpolants i);
    /// The vertex flicker: the glow's scale and its flickered scale.
    static float2 flicker(D4Interpolants i);
    static float3 surfaceNormal(D4Interpolants i, float2 uv);
}

/// The plain variant: every map at TEXCOORD9.zw.
public struct HatredLayoutPlain : IHatredLayout
{
    static float2 mainUv(D4Interpolants i) { return i.texcoord9().zw; }
    static float2 dissolveUv(D4Interpolants i)
    {
        return mat(ZSwitchUVsetsUVDissolve) == 1.0 ? i.texcoord9().xy : i.texcoord10().xy;
    }
    static float2 flicker(D4Interpolants i) { return i.texcoord11().xy; }
    static float3 surfaceNormal(D4Interpolants i, float2 uv) { return d4UnpackNormal(d4Sample(normal, uv).xy); }
}

/// The flowing variant: the maps at TEXCOORD10.zw, and a detail normal (tex47)
/// that a flow map (tex88) drags along in two phases, laid over the normal
/// where tex12 says.
public struct HatredLayoutFlow : IHatredLayout
{
    static float2 mainUv(D4Interpolants i) { return i.texcoord10().zw; }
    static float2 dissolveUv(D4Interpolants i)
    {
        return mat(ZSwitchUVsetsUVDissolve) == 1.0 ? i.texcoord10().xy : i.texcoord11().xy;
    }
    static float2 flicker(D4Interpolants i) { return i.texcoord12().xy; }
    static float3 surfaceNormal(D4Interpolants i, float2 uv)
    {
        float2 flowUv = i.texcoord8().xy;
        float2 flow = d4Sample(tex88, flowUv).xy * 2.0 - 1.0;
        float t = d4Time() * mat(FlowmapSpeed);
        float phaseA = frac(t + 0.5), phaseB = frac(t);
        float2 offset = float2(-(flow.x * mat(Layer1FlowPower)), mat(Layer1FlowPower) * flow.y);
        float2 layerUv = flowUv * float2(mat(Layer1UScale), mat(Layer1VScale)) * mat(LayeredTiling1);
        float3 a = d4UnpackNormal(d4Sample(tex47, layerUv + phaseA * offset).xy);
        float3 b = d4UnpackNormal(d4Sample(tex47, phaseB * offset + layerUv).xy);
        float3 layer = lerp(b, a, abs((0.5 - phaseB) * 2.0));

        float3 n = d4UnpackNormal(d4Sample(normal, uv).xy);
        float k = mat(EnvNormalBlendOverwriteStrength);
        float3 blended = normalize(float3((layer.xy + n.xy) - k * n.xy, k * (layer.z - n.z) + n.z));
        return lerp(n, blended, d4Sample(tex12, uv).x);
    }
}

public struct EnvHatredDissolve<L : IHatredLayout> : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float2 uv = L.mainUv(i);
        float4 base = d4Sample(albedo, uv);
        float3 n = L.surfaceNormal(i, uv);

        // The dissolve: the map, weighted by a direction (the bounds' axis or
        // the map's V), against how far it has run.
        float2 dissolveUv = L.dissolveUv(i);
        bool flip = mat(EnvFlipDirection) > 0.5;
        float along = d4DissolveDirection(i);
        float directional = 1.0;
        if (mat(DissolveDirectionalMethods) == 1.0)
            directional = flip ? 1.0 - along : along;
        else if (mat(DissolveDirectionalMethods) == 2.0)
            directional = flip ? dissolveUv.y : 1.0 - dissolveUv.y;
        float value = directional * lerp(1.0, d4Sample(tex94, dissolveUv).x, mat(AlphaTextureDissolveContribution));
        float run = mat(DissolveAnimationMethod) == 1.0 ? mat(DissolveContribution)
                                                         : saturate(d4AppearanceAge() * mat(Speed));
        float progress = mat(EnvUseFadeIn) > 0.5 ? run : 1.0 - run;
        float edge = saturate(mat(DissolveEdgeHarshness) * (progress - value));

        // The glow's mask: the emissive map, the vertex flicker and the rim
        // (FresnelContributionMethods 2 the rim, 1 its inverse).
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

        // The colour: the albedo towards the emissive colours (the second
        // where the rim is weak), then the edge's colour.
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

        // The glow, day or night, the edge's added; its faint values dithered.
        float glow = mat(EnvEmissiveMultiplier) * mask;
        glow = edgeOn ? glow + mat(DissolveEmissiveIntensity) * (1.0 - edge) : glow;
        glow = lerp(mat(EmissiveMultiplierNight), mat(EmissiveMultiplierDay), d4Wetness().x) * glow;
        float threshold = d4DitherThreshold(i.position().xy);
        glow = glow > 0.00499999989 ? glow : (glow * 200.0 >= threshold ? 0.00499999989 : 0.0);

        float metal = mat(EnvUseMetalnessTexture) > 0.5 ? mat(Metalness) * d4Sample(metal, uv).x : mat(Metalness);
        float fade = saturate(base.a * i.color0().x + d4DitherNoise(i.position().xy) * -0.899999976 * mat(BluenoiseAlphaMult));

        D4Surface s;
        s.albedo = color;
        s.roughness = d4RoughnessLerp(d4Sample(roughness, uv).x, mat(EnvRoughnessLerp));
        s.metal = saturate(metal * 1.20000005);
        s.ao = d4Sample(ao, uv).x;
        s.normal = n;
        s.emission = mat(ENVEmissiveExposureCompensation) > 0.5 ? d4Unexposed(glow) : glow;
        s.coverage = 1.0;
        s.alpha = d4DitherVisible(i, threshold) * saturate((value < progress ? 10.0 : 0.0) * fade);
        d4PropHitFlashOn(s, i);
        return s;
    }
};
