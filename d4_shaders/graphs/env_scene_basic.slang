// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The scenes' world-dyed surface without the HSV shift: the vertex-animated
// basics (wobble, breathing, rotate), the golden image's and the box-tiled one.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// `_tilingScaleBB`: the first set tiled by the bounding box's scale (TEXCOORD7.w).
public struct PropSetsTiledBB : IPropSets
{
    static float4 set0(D4Interpolants i)
    {
        float4 uv = i.texcoord8();
        return float4((i.texcoord7().w * 0.170940176) * uv.xy, uv.zw);
    }
    static float4 set1(D4Interpolants i) { return i.texcoord9(); }
    static float4 set2(D4Interpolants i) { return i.texcoord10(); }
}

/// EnvWorldDyeHsv's surface without its HSV shift, on @p S's sets.
public struct EnvSceneNoHsv<S : IPropSets> : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float4 set0 = S.set0(i), set1 = S.set1(i);
        float4 base = d4Sample(albedo, set0.xy);
        float3 dyed = d4WorldDye(base.rgb, d4WorldPosition(i), d4ViewToWorld(i.viewNormal()), set1.zw);
        float3 color = saturate((mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb) * mat(EnvAlbedoBrightness));
        float2 uv = mat(StandardTextureUVType) == 0.0 ? set0.xy : float2(0.0, 0.0);
        float threshold = d4DitherThreshold(i.position().xy);
        float visible = d4DitherVisible(i, threshold);
        float alpha = saturate(mat(AlphaScalar) * base.a);

        D4Surface s;
        s.albedo = lerp(color, saturate(d4LumaRec709(color)), mat(EnvDoHelltideMods) * d4HelltideDesaturation());
        s.roughness = d4RoughnessLerp(d4Sample(roughness, uv).x, mat(EnvRoughnessLerp));
        s.metal = saturate(d4Sample(metal, uv).x * 1.20000005);
        s.ao = d4Sample(ao, d4AoUv(uv, set1.xy, set0.zw)).x;
        s.normal = d4UnpackNormal(d4Sample(normal, uv).xy);
        s.emission = threshold <= 0.0 ? 0.00499999989 : 0.0;
        s.coverage = lerp(visible, visible * alpha, mat(EnvAlphaInfluence));
        s.alpha = alpha;
        return s;
    }
};

/// `scene_def_gbuff_basic_vertanim_rotate_z_alphatest_doublesided`: the same, passing
/// light through in the material's translucency colour.
public struct EnvSceneNoHsvTranslucent<S : IPropSets> : ID4TranslucentGraph
{
    public static D4Surface evaluate(D4Interpolants i) { return EnvSceneNoHsv<S>.evaluate(i); }
    public static float4 translucency(D4Surface s, D4Interpolants i)
    {
        return d4ThinTranslucency(true, mat(TranslucencyColor).xyz);
    }
};
