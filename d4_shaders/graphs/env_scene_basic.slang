// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The scenes' world-dyed surface without the HSV shift: the vertex-animated
// basics (wobble, breathing, rotate), the golden image's and the box-tiled one.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

/// `_tilingScaleBB`: the first set tiled by the bounding box's scale (TEXCOORD7.w).
public struct PropSetsTiledBB : IPropSets
{
    static float4 set0(Interpolants i)
    {
        float4 uv = i.texcoord8();
        return float4((i.texcoord7().w * 0.170940176) * uv.xy, uv.zw);
    }
    static float4 set1(Interpolants i) { return i.texcoord9(); }
    static float4 set2(Interpolants i) { return i.texcoord10(); }
}

/// EnvWorldDyeHsv's surface without its HSV shift, on @p S's sets.
public struct EnvSceneNoHsv<S : IPropSets> : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float4 set0 = S.set0(i), set1 = S.set1(i);
        float4 base = sampleMap(albedo, set0.xy);
        float3 dyed = env::worldDyed(base.rgb, worldPosition(i), viewToWorld(i.viewNormal()), set1.zw);
        float3 color = saturate((mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb) * mat(EnvAlbedoBrightness));
        float2 uv = mat(StandardTextureUVType) == UvSet.First ? set0.xy : float2(0.0, 0.0);
        float threshold = ditherThreshold(i.position().xy);
        float visible = ditherVisible(i, threshold);
        float alpha = saturate(mat(AlphaScalar) * base.a);

        Surface s;
        s.albedo = helltideDesaturate(color);
        s.roughness = roughnessLerp(sampleMap(roughness, uv).x, mat(EnvRoughnessLerp));
        s.metal = boostedMetal(sampleMap(metal, uv).x);
        s.ao = sampleMap(ao, env::occlusionUv(uv, set1.xy, set0.zw)).x;
        s.normal = unpackNormal(sampleMap(normal, uv).xy);
        s.emission = threshold <= 0.0 ? kGlowFloor : 0.0;
        s.coverage = lerp(visible, visible * alpha, mat(EnvAlphaInfluence));
        s.alpha = alpha;
        return s;
    }
};

/// `scene_def_gbuff_basic_vertanim_rotate_z_alphatest_doublesided`: the same, passing
/// light through in the material's translucency colour.
public struct EnvSceneNoHsvTranslucent<S : IPropSets> : ITranslucentGraph
{
    public static Surface evaluate(Interpolants i) { return EnvSceneNoHsv<S>.evaluate(i); }
    public static float4 translucency(Surface s, Interpolants i)
    {
        return env::thinTranslucency(true, mat(TranslucencyColor).xyz);
    }
};
