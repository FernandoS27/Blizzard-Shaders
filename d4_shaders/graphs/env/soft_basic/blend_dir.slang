// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The directional blends' soft surfaces (`scene_def_gsoft_blenddir`, `prop_def_gsoft_blenddir` and
// its dissolving form).

#include "prelude.slangh"
__include "graphs/env/blend_dir/blend_dir";
__include "graphs/env/prop/dissolve";

/// How a soft directional blend colours its base and layer.
public interface ISoftBlendDirColor
{
    /// The albedo from the base's dyed @p dyed (its map's alpha @p alpha), the layer's
    /// albedo @p layer and the layer's weight @p blend.
    static float3 color(float3 dyed, float alpha, float3 layer, float blend);
}

/// The scenes': EnvBlendDir's HSV shift on the base, and on the layer where
/// UseHSVOnSecondLayer says, both masked by the base's alpha.
public struct SoftBlendDirHsv : ISoftBlendDirColor
{
    public static float3 color(float3 dyed, float alpha, float3 layer, float blend)
    {
        float3 tint = mat(ColorTint).xyz;
        float hsvMask = lerp(1.0, alpha, mat(UseAlphaColorAsHSVMask));
        float3 color = lerp(dyed, hsvToRgb(hsvShift(rgbToHsv(dyed * tint), mat(HSVHueShift), mat(HSVSaturation),
                                                    mat(HSVValue))),
                            hsvMask);
        float3 layerShifted = hsvToRgb(hsvShift(rgbToHsv(tint * layer), mat(HSVHueShift), mat(HSVSaturation),
                                                mat(HSVValue)));
        float3 layerColor = (layerShifted - layer) * hsvMask * mat(UseHSVOnSecondLayer) + layer;
        return env::softPlainAlbedo(lerp(color, layerColor, blend));
    }
};

/// The props': no HSV shift.
public struct SoftBlendDirPlain : ISoftBlendDirColor
{
    public static float3 color(float3 dyed, float alpha, float3 layer, float blend)
    {
        return env::softPlainAlbedo(lerp(dyed, layer, blend));
    }
};

/// EnvBlendDir's surface with the soft forms' weight (the height may be inverted), no
/// glow, and the base's map coloured by @p C.
public struct EnvSoftBlendDirOf<C : ISoftBlendDirColor> : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        BlendDirLayout uv = BlendDirLayout.at7(i);
        float4 base = sampleMap(albedo, uv.maps.albedo);
        float3 n = unpackNormal(sampleMap(normal, uv.maps.albedo).xy);
        env::BlendLayer layer = env::blendLayer(uv.layer);
        float blend = env::softBlendDirWeight(n, layer.albedo.w, i);
        float3 dyed = env::dyedAlbedo(base.rgb, uv.maps.dyeMask, i);

        float2 aoUv = uv.maps.albedo;
        if (mat(OverrideAOUVSet) == AoUvSet.Third)
            aoUv = uv.maps.aoThird;
        else if (mat(OverrideAOUVSet) == AoUvSet.Second)
            aoUv = uv.maps.aoSecond;

        float threshold = ditherThreshold(i.position().xy);
        Surface s;
        s.albedo = C.color(dyed, base.a, layer.albedo.rgb, blend);
        s.roughness = roughnessLerp(lerp(sampleMap(roughness, uv.maps.albedo).x, layer.roughness, blend), mat(EnvRoughnessLerp));
        s.metal = boostedMetal(lerp(sampleMap(metal, uv.maps.albedo).x, layer.metal, blend));
        s.ao = lerp(sampleMap(ao, aoUv).x, layer.ao, blend);
        s.normal = lerp(n, layer.normal, blend);
        s.emission = 0.0;
        s.coverage = ditherVisible(i, threshold);
        s.alpha = base.a;
        return s;
    }
};

/// The props': the same with their hit flash, which leaves the emission dark.
public struct EnvSoftPropBlendDirOf<C : ISoftBlendDirColor> : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        Surface s = EnvSoftBlendDirOf<C>.evaluate(i);
        env::propHitFlashOn(s, i, false);
        return s;
    }
};

public typealias EnvSoftBlendDir = EnvSoftBlendDirOf<SoftBlendDirHsv>;
public typealias EnvSoftPropBlendDir = EnvSoftPropBlendDirOf<SoftBlendDirPlain>;

/// The dissolving form's sets: the base and the occlusion's second set on TEXCOORD9, its third
/// set and the layer on 10, the dissolve map and the dye's mask on 11.
public struct SoftBlendDirDissolveUvs
{
    public BlendDirLayout sets;
    public float2 dissolve;

    public static SoftBlendDirDissolveUvs at9(Interpolants i)
    {
        SoftBlendDirDissolveUvs u;
        split(i.texcoord9(), u.sets.maps.albedo, u.sets.maps.aoSecond);
        split(i.texcoord10(), u.sets.maps.aoThird, u.sets.layer);
        split(i.texcoord11(), u.dissolve, u.sets.maps.dyeMask);
        return u;
    }
};

/// `prop_def_gsoft_blenddir_dissolve`: the props' blend (the G-buffer's weight, no HSV shift)
/// under the bounds' dissolve, without its edge; kept where the vertex fade and the dissolve
/// keep it. The alpha (no test) is the dissolve's keep times the albedo's alpha (its share
/// EnvColorTextureAlphaInfluence), cut by the blue noise, times the soft edge.
public struct EnvSoftPropBlendDirDissolve : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        SoftBlendDirDissolveUvs at = SoftBlendDirDissolveUvs.at9(i);
        BlendDirLayout uv = at.sets;
        float4 base = sampleMap(albedo, uv.maps.albedo);
        float3 n = unpackNormal(sampleMap(normal, uv.maps.albedo).xy);
        env::BlendLayer layer = env::blendLayer(uv.layer);
        float blend = env::blendDirWeight(n, layer.albedo.w, i);
        float3 dyed = env::dyedAlbedo(base.rgb, uv.maps.dyeMask, i);
        env::Dissolve d = env::dissolve(i, at.dissolve);
        float keep = d.value < d.progress ? 1.0 : 0.0;

        float2 aoUv = uv.maps.albedo;
        if (mat(OverrideAOUVSet) == AoUvSet.Third)
            aoUv = uv.maps.aoThird;
        else if (mat(OverrideAOUVSet) == AoUvSet.Second)
            aoUv = uv.maps.aoSecond;

        float noise = ditherNoise(i.position().xy);
        float threshold = ditherThreshold(i.position().xy);
        float alpha = lerp(1.0, base.a, mat(EnvColorTextureAlphaInfluence)) * keep;

        Surface s;
        s.albedo = SoftBlendDirPlain.color(dyed, base.a, layer.albedo.rgb, blend);
        s.roughness = roughnessLerp(lerp(sampleMap(roughness, uv.maps.albedo).x, layer.roughness, blend), mat(EnvRoughnessLerp));
        s.metal = boostedMetal(lerp(sampleMap(metal, uv.maps.albedo).x, layer.metal, blend));
        s.ao = lerp(sampleMap(ao, aoUv).x, layer.ao, blend);
        s.normal = lerp(n, layer.normal, blend);
        s.emission = threshold <= 0.0 ? kGlowFloor : 0.0;
        s.coverage = ditherVisible(i, threshold) * keep;
        s.alpha = env::softEdge(i) * saturate(blueNoiseAlphaCut(noise) + alpha);
        env::propHitFlashOn(s, i);
        return s;
    }
};
