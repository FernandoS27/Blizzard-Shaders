// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The multimat's variants (EnvSceneMultiMat): the prop with the hit flash, the
// translucent ones (their translucency map's colour or luma, as the translucent
// props'), one that glows near its bounds' top, and the two-material gold test
// whose glow follows a fresnel.

#include "prelude.slangh"
__include "graphs/env/scene/multimat";

/// `prop_def_gbuff_multimat`: the scene's multimat with the props' hit flash.
public struct EnvPropMultiMat : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        Surface s = EnvSceneMultiMat.evaluate(i);
        env::propHitFlashOn(s, i);
        return s;
    }
};

/// A translucent multimat's maps: the translucency map and the masks, then the
/// occlusion and the normal map.
public struct MultiMatTranslucentUvs
{
    public float2 translucency, masks, ao, normal;

    public __init(float4 set0, float4 set1)
    {
        split(set0, translucency, masks);
        split(set1, ao, normal);
    }

    public static MultiMatTranslucentUvs at7(Interpolants i) { return MultiMatTranslucentUvs(i.texcoord7(), i.texcoord8()); }
    /// After the object position on TEXCOORD7.
    public static MultiMatTranslucentUvs at8(Interpolants i) { return MultiMatTranslucentUvs(i.texcoord8(), i.texcoord9()); }
    public static float3 objectPos(Interpolants i) { return i.texcoord7().xyz; }
};

/// Where a translucent multimat's maps sit, what it glows, and whether its
/// translucency takes the albedo.
public interface IMultiMatTranslucent
{
    static MultiMatTranslucentUvs uvs(Interpolants i);
    static float glow(Interpolants i);
    /// The albedo as the glow tints it.
    static float3 tinted(float3 albedo, float glow);
    static float3 passed(float3 color, float3 albedo);
}

/// `scene_def_gbuff_multimat_translucent`: the light passed takes the albedo.
public struct MultiMatTranslucentScene : IMultiMatTranslucent
{
    public static MultiMatTranslucentUvs uvs(Interpolants i) { return MultiMatTranslucentUvs.at7(i); }
    public static float glow(Interpolants i) { return 0.0; }
    public static float3 tinted(float3 albedo, float glow) { return albedo; }
    public static float3 passed(float3 color, float3 albedo) { return color * albedo; }
};

/// `prop_def_gbuff_multimat_translucent`.
public struct MultiMatTranslucentProp : IMultiMatTranslucent
{
    public static MultiMatTranslucentUvs uvs(Interpolants i) { return MultiMatTranslucentUvs.at7(i); }
    public static float glow(Interpolants i) { return 0.0; }
    public static float3 tinted(float3 albedo, float glow) { return albedo; }
    public static float3 passed(float3 color, float3 albedo) { return color; }
};

/// `*_multimat_emissive_translucent`: TEXCOORD7 is the object position; the glow
/// fades out a tenth of a unit below its distance from the bounds' top.
public struct MultiMatTranslucentEmissive : IMultiMatTranslucent
{
    /// How much the glow tints the albedo toward Color.
    static const float kGlowTint = 3.0;

    public static MultiMatTranslucentUvs uvs(Interpolants i) { return MultiMatTranslucentUvs.at8(i); }
    public static float glow(Interpolants i) { return env::wickGlow(MultiMatTranslucentUvs.objectPos(i)); }
    public static float3 tinted(float3 albedo, float glow) { return lerp(albedo, mat(Color).xyz, glow * kGlowTint); }
    public static float3 passed(float3 color, float3 albedo) { return color; }
};

public struct EnvMultiMatTranslucent<L : IMultiMatTranslucent> : ITranslucentGraph
{
    public static Surface evaluate(Interpolants i)
    {
        MultiMatTranslucentUvs uv = L.uvs(i);
        float glow = L.glow(i);
        Surface s = env::multiMatLayers(sampleMap(albedo, uv.masks));
        s.albedo = L.tinted(s.albedo, glow);
        s.ao = sampleMap(ao, uv.ao).x;
        s.normal = unpackNormal(sampleMap(normal, uv.normal).xy);
        s.emission = glow;
        s.coverage = ditherVisible(i, ditherThreshold(i.position().xy));
        s.alpha = 1.0;
        return s;
    }

    public static float4 translucency(Surface s, Interpolants i)
    {
        float4 t = sampleMap(env::translucencyMap, L.uvs(i).translucency);
        return env::thinTranslucency(t, L.passed(env::translucencyTint(t) * t.a, s.albedo));
    }
};

/// `prop_def_gbuff_goldtest_multimat`: two flat materials, and a glow on a
/// fresnel band (its rim from the normal map's positive half, unnormalised),
/// divided by the exposure.
public struct EnvPropGoldTest : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        MultiMatUvs uv = MultiMatUvs(i);
        float4 m = sampleMap(albedo, uv.masks);
        float3 n = unpackNormal(sampleMap(normal, uv.normal).xy);
        float3 rim = tangentToView(max(n, 0.0), i);
        float f = saturate(pow(abs(dot(normalize(-i.viewPosition()), rim)), mat(FresnelPower)));
        float band = pow(1.0 - f, mat(FresnelOut)) * pow(f, mat(FresnelIn));
        float glow = saturate(mat(Value) * (matOn(FresnelInverse) ? band : 1.0 - band));

        Surface s;
        s.albedo = lerp(mat(MultiMatAlbedo00).xyz, mat(MultiMatAlbedo01).xyz, m.x);
        s.roughness = lerp(mat(MultiMatRoughness00), mat(MultiMatRoughness01), m.x);
        s.metal = lerp(mat(MultiMatMetallic00), mat(MultiMatMetallic01), m.x);
        s.ao = sampleMap(ao, uv.ao).x;
        s.normal = n;
        s.emission = glow * inverseExposure();
        s.coverage = ditherVisible(i, ditherThreshold(i.position().xy));
        s.alpha = 1.0;
        return s;
    }
};
