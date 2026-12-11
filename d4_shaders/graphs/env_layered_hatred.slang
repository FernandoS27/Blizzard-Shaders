// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Hatred's layered environment shaders (`*_vertAnim_hatred`): layer 1 flows
// along a flow map, and the mask's cavities glow.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// The two phases of a flow map, half a period apart, and how far the blend
/// leans to the first.
struct D4FlowPhases
{
    float2 uvA;
    float2 uvB;
    float w;
};

/// The flow map at @p flowUv moves @p base by its own two phases.
D4FlowPhases d4FlowPhases(float2 flowUv, float2 base, float speed, float power)
{
    float t = d4Time() * speed;
    float phase0 = frac(t), phase1 = frac(t + 0.5);
    float2 flow = d4Sample(tex88, flowUv).xy * 2.0 - 1.0;
    float2 d = float2(-(flow.x * power), power * flow.y);
    D4FlowPhases f;
    f.uvA = phase1 * d + base;
    f.uvB = phase0 * d + base;
    f.w = abs((0.5 - phase0) * 2.0);
    return f;
}

/// The mask's cavities, the hatred glow and the cavity roughness read.
float d4HatredCavity(float4 mask)
{
    float c = saturate(mask.x * 2.0);
    return 1.0 - c * c * (3.0 - c * 2.0);
}

/// A glow under 0.005 dithers to 0.005 or none.
float d4DitheredGlow(float glow, float threshold)
{
    return glow > 0.00499999989 ? glow : (glow * 200.0 >= threshold ? 0.00499999989 : 0.0);
}

/// d4EnvLayered1Base's roughness with the cavity term spelled as the hatred
/// programs keep it: their glow shares (1 - smooth) so it is not folded.
float d4HatredRoughness(float4 mask, float layerRough, float cavity)
{
    float edgeRough = saturate(
        d4SmoothScaled(saturate((((1.0 - mask.y) + cavity) - mat(LayeredCavityRoughMin)) /
                                (mat(LayeredCavityRoughMax) - mat(LayeredCavityRoughMin))),
                       mat(LayeredCavityRoughMultiplier)) +
        saturate(d4SmoothScaled(saturate((mask.x - mat(LayeredEdgeRoughMin)) /
                                         (mat(LayeredEdgeRoughMax) - mat(LayeredEdgeRoughMin))),
                                mat(LayeredEdgeRoughMultiplier)) +
                 d4SmoothScaled(saturate((mask.x - mat(LayeredEdgeRoughMin1)) /
                                         (mat(LayeredEdgeRoughMax1) - mat(LayeredEdgeRoughMin1))),
                                mat(LayeredEdgeRoughMultiplier1))));
    return d4RoughnessLerp(saturate(lerp(layerRough, saturate(layerRough + edgeRough), edgeRough)),
                           mat(EnvRoughnessLerp));
}

/// `scene_def_gbuff_layered_directional_blend_vertAnim_hatred`: the one-layer
/// blend with layer 1 flowing (TEXCOORD7's flow map) and no metal texture.
public struct EnvLayered1Hatred : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float2 uv = i.texcoord7().xy;
        D4FlowPhases f = d4FlowPhases(uv, d4Layer1Uv(uv, i.texcoord8().xy), mat(FlowmapSpeed), mat(Layer1FlowPower));
        D4Layer1 layer;
        layer.normal = lerp(d4UnpackNormal(d4Sample(tex47, f.uvB).xy), d4UnpackNormal(d4Sample(tex47, f.uvA).xy), f.w);
        layer.strength = mat(EnvNormalBlendOverwriteStrength);
        layer.albedo = lerp(d4Sample(tex11, f.uvB).rgb, d4Sample(tex11, f.uvA).rgb, f.w);
        layer.rough = lerp(d4Sample(tex112, f.uvB).x, d4Sample(tex112, f.uvA).x, f.w);
        layer.metal = mat(Metalness);

        D4Layered1 l = d4EnvLayered1Base(i, uv, layer);
        D4Surface s = l.s;
        float cavity = d4HatredCavity(l.mask);
        s.albedo = d4Helltide(saturate(mat(EnvAlbedoBrightness) * s.albedo));
        s.roughness = d4HatredRoughness(l.mask, mat(LayeredRoughnessMultiplier) * layer.rough, cavity);
        s.emission = d4DitheredGlow(mat(LayeredCavityEmissiveMul) * cavity, l.threshold);
        s.coverage = 1.0;
        return s;
    }
};

/// `scene_def_gbuff_layered_2_directional_blend_vertAnim_hatred`: its vertex
/// program's TEXCOORD8 comes first; the template's dither emission.
public struct Layered2HatredProgram : IEnvLayered2Program
{
    public static float2 maskUv(D4Interpolants i) { return i.texcoord7().xy; }
    public static float2 layer1Uv(D4Interpolants i, float which) { return d4LayerUv(which, i.texcoord9().xy, i.texcoord9().zw); }
    public static float2 layer2Uv(D4Interpolants i, float which) { return d4LayerUv(which, i.texcoord10().xy, i.texcoord11().xy); }
    public static float2 dyeMaskUv(D4Interpolants i) { return i.texcoord10().zw; }
    public static float2 hsvMaskUv(D4Interpolants i) { return float2(0.0, 0.0); }
    public static float2 tile(float2 uv, float2 scale, float tiling, D4Interpolants i) { return d4LayerTile(uv, scale, tiling); }
    [ForceInline] public static bool hsvShift() { return false; }
    [ForceInline] public static bool emission() { return true; }
    [ForceInline] public static bool worldPositionLine() { return false; }
};

/// The two-layer blend; its occlusion is the mask's y as it is.
public struct EnvLayered2Hatred : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        D4Surface s = d4EnvLayered2<Layered2HatredProgram>(i);
        s.ao = d4Sample(tex108, i.texcoord7().xy).y;
        return s;
    }
};

/// `_emissive`'s glow: an emissive mask (tex86 at TEXCOORD11.zw), sharpened
/// where UseSharpen says.
float d4HatredGlowMask(D4Interpolants i) { return d4SharpenedMask(d4Sample(tex86, i.texcoord11().zw).x); }

/// The glow picks a colour off a ramp (tex89) laid over the dyed albedo.
public struct Layered2HatredEmissive : IEnvLayered2Variant
{
    [ForceInline] public static bool hsvMasked() { return true; }
    public static float3 afterDye(float3 color, D4Layered2Tints t, D4Interpolants i)
    {
        float g = saturate(d4HatredGlowMask(i));
        float2 rampUv = float2(g, 0.0);
        float3 ramp = tex89.SampleGrad(rampSampler, rampUv, d4DdxCoarse(rampUv) * d4GradientScale().x,
                                       d4DdyCoarse(rampUv) * d4GradientScale().y).rgb;
        return lerp(color, mat(EmissiveColor).xyz * ramp, mat(EmissiveColorLerp) * g);
    }
    [ForceInline] public static float roughness(float rough, D4Interpolants i) { return rough; }
    [ForceInline] public static bool emissive() { return false; }
    [ForceInline] public static float emission(D4Layered2Tints t, float threshold) { return 0.0; }
    [ForceInline] public static float alpha(float blend, float alpha1, float alpha2, D4Interpolants i) { return 0.0; }
};

/// `scene_def_gbuff_layered_2_directional_blend_vertAnim_hatred_emissive`: the
/// glow's mask is the emission, by EnvEmissiveMultiplier, its faint values dithered.
public struct EnvLayered2HatredEmissive : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        D4Surface s = d4EnvLayered2Ex<Layered2HatredProgram, Layered2HatredEmissive>(i);
        s.emission = d4DitheredGlow(mat(EnvEmissiveMultiplier) * d4HatredGlowMask(i), d4DitherThreshold(i.position().xy));
        return s;
    }
};
