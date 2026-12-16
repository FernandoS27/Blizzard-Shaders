// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Hatred's layered environment shaders (`*_vertAnim_hatred`): layer 1 flows
// along a flow map, and the mask's cavities glow.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

namespace diablo4::env
{
/// The two phases of a flow map, half a period apart, and how far the blend
/// leans to the first.
struct FlowPhases
{
    float2 uvA;
    float2 uvB;
    float w;
};

/// The flow map at @p flowUv moves @p base by its own two phases.
FlowPhases flowPhases(float2 flowUv, float2 base, float speed, float power)
{
    float t = scene::time() * speed;
    float phase0 = frac(t), phase1 = frac(t + 0.5);
    float2 flow = sampleMap(tex88, flowUv).xy * 2.0 - 1.0;
    float2 d = float2(-(flow.x * power), power * flow.y);
    FlowPhases f;
    f.uvA = phase1 * d + base;
    f.uvB = phase0 * d + base;
    f.w = abs((0.5 - phase0) * 2.0);
    return f;
}

/// The mask's cavities, the hatred glow and the cavity roughness read.
float hatredCavity(float4 mask)
{
    float c = saturate(mask.x * 2.0);
    return 1.0 - smoothCurve(c);
}

/// layered1Base's roughness with the cavity term spelled as the hatred
/// programs keep it: their glow shares (1 - smooth) so it is not folded.
float hatredRoughness(float4 mask, float layerRough, float cavity)
{
    float edgeRough = saturate(
        smoothScaled(saturate((((1.0 - mask.y) + cavity) - mat(LayeredCavityRoughMin)) /
                                (mat(LayeredCavityRoughMax) - mat(LayeredCavityRoughMin))),
                       mat(LayeredCavityRoughMultiplier)) +
        saturate(smoothScaled(saturate((mask.x - mat(LayeredEdgeRoughMin)) /
                                         (mat(LayeredEdgeRoughMax) - mat(LayeredEdgeRoughMin))),
                                mat(LayeredEdgeRoughMultiplier)) +
                 smoothScaled(saturate((mask.x - mat(LayeredEdgeRoughMin1)) /
                                         (mat(LayeredEdgeRoughMax1) - mat(LayeredEdgeRoughMin1))),
                                mat(LayeredEdgeRoughMultiplier1))));
    return roughnessLerp(saturate(lerp(layerRough, saturate(layerRough + edgeRough), edgeRough)),
                           mat(EnvRoughnessLerp));
}

/// `_emissive`'s glow: an emissive mask (tex86 at TEXCOORD11.zw), sharpened
/// where UseSharpen says.
float hatredGlowMask(Interpolants i) { return sharpenedMask(sampleMap(tex86, i.texcoord11().zw).x); }
} // namespace diablo4::env

/// `scene_def_gbuff_layered_directional_blend_vertAnim_hatred`: the one-layer
/// blend with layer 1 flowing (TEXCOORD7's flow map) and no metal texture.
public struct EnvLayered1Hatred : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float2 uv = i.texcoord7().xy;
        env::FlowPhases f = env::flowPhases(uv, env::layer1Uv(uv, i.texcoord8().xy), mat(FlowmapSpeed), mat(Layer1FlowPower));
        env::Layer1 layer;
        layer.normal = lerp(unpackNormal(sampleMap(tex47, f.uvB).xy), unpackNormal(sampleMap(tex47, f.uvA).xy), f.w);
        layer.strength = mat(EnvNormalBlendOverwriteStrength);
        layer.albedo = lerp(sampleMap(tex11, f.uvB).rgb, sampleMap(tex11, f.uvA).rgb, f.w);
        layer.rough = lerp(sampleMap(tex112, f.uvB).x, sampleMap(tex112, f.uvA).x, f.w);
        layer.metal = mat(Metalness);

        env::Layered1 l = env::layered1Base(i, uv, layer);
        Surface s = l.s;
        float cavity = env::hatredCavity(l.mask);
        s.albedo = env::helltide(saturate(mat(EnvAlbedoBrightness) * s.albedo));
        s.roughness = env::hatredRoughness(l.mask, mat(LayeredRoughnessMultiplier) * layer.rough, cavity);
        s.emission = ditheredGlow(mat(LayeredCavityEmissiveMul) * cavity, l.threshold);
        s.coverage = 1.0;
        return s;
    }
};

/// `scene_def_gbuff_layered_2_directional_blend_vertAnim_hatred`: its vertex
/// program's TEXCOORD8 comes first; the template's dither emission.
public struct Layered2HatredProgram : IEnvLayered2Program
{
    public static float2 layer1Uv(Interpolants i, float which) { return env::layerUv(which, i.texcoord9().xy, i.texcoord9().zw); }
    public static float2 layer2Uv(Interpolants i, float which) { return env::layerUv(which, i.texcoord10().xy, i.texcoord11().xy); }
    public static float2 dyeMaskUv(Interpolants i) { return i.texcoord10().zw; }
};

/// The two-layer blend; its occlusion is the mask's y as it is.
public struct EnvLayered2Hatred : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        Surface s = env::layered2<Layered2HatredProgram>(i);
        s.ao = sampleMap(tex108, i.texcoord7().xy).y;
        return s;
    }
};

/// The glow picks a colour off a ramp (tex89) laid over the dyed albedo.
public struct Layered2HatredEmissive : IEnvLayered2Variant
{
    public override static float3 afterDye(float3 color, env::Layered2Tints tints, Interpolants i)
    {
        float g = saturate(env::hatredGlowMask(i));
        float2 rampUv = float2(g, 0.0);
        float3 ramp = sampleMapWith(tex89, rampSampler, rampUv).rgb;
        return lerp(color, mat(EmissiveColor).xyz * ramp, mat(EmissiveColorLerp) * g);
    }
};

/// `scene_def_gbuff_layered_2_directional_blend_vertAnim_hatred_emissive`: the
/// glow's mask is the emission, by EnvEmissiveMultiplier, its faint values dithered.
public struct EnvLayered2HatredEmissive : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        Surface s = env::layered2Ex<Layered2HatredProgram, Layered2HatredEmissive>(i);
        s.emission = ditheredGlow(mat(EnvEmissiveMultiplier) * env::hatredGlowMask(i), ditherThreshold(i.position().xy));
        return s;
    }
};
