// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The multimat's variants (EnvSceneMultiMat): the prop with the hit flash, the
// translucent ones (their translucency map's colour or luma, as the translucent
// props'), one that glows near its bounds' top, and the two-material gold test
// whose glow follows a fresnel.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

namespace diablo4::env
{
/// The five flat materials laid by @p masks's four channels: albedo, roughness and
/// metalness, the rest left unset.
Surface multiMatLayers(float4 masks)
{
    float r = lerp(mat(MultiMatRoughness00), mat(MultiMatRoughness01), masks.x);
    float k = lerp(mat(MultiMatMetallic00), mat(MultiMatMetallic01), masks.x);
    float3 c = lerp(mat(MultiMatAlbedo00).xyz, mat(MultiMatAlbedo01).xyz, masks.x);
    r = lerp(r, mat(MultiMatRoughness02), masks.y);
    k = lerp(k, mat(MultiMatMetallic02), masks.y);
    c = lerp(c, mat(MultiMatAlbedo02).xyz, masks.y);
    r = lerp(r, mat(MultiMatRoughness03), masks.z);
    k = lerp(k, mat(MultiMatMetallic03), masks.z);
    c = lerp(c, mat(MultiMatAlbedo03).xyz, masks.z);

    Surface s;
    s.albedo = lerp(c, mat(MultiMatAlbedo04).xyz, masks.w);
    s.roughness = lerp(r, mat(MultiMatRoughness04), masks.w);
    s.metal = lerp(k, mat(MultiMatMetallic04), masks.w);
    return s;
}
} // namespace diablo4::env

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

/// Where a translucent multimat's maps sit, what it glows, and whether its
/// translucency takes the albedo.
public interface IMultiMatTranslucent
{
    /// The translucency map's UV (xy) and the mask's (zw).
    static float4 set0(Interpolants i);
    /// The occlusion's UV (xy) and the normal map's (zw).
    static float4 set1(Interpolants i);
    static float glow(Interpolants i);
    /// The albedo as the glow tints it.
    static float3 tinted(float3 albedo, float glow);
    static float3 passed(float3 color, float3 albedo);
}

/// `scene_def_gbuff_multimat_translucent`: the light passed takes the albedo.
public struct MultiMatTranslucentScene : IMultiMatTranslucent
{
    public static float4 set0(Interpolants i) { return i.texcoord7(); }
    public static float4 set1(Interpolants i) { return i.texcoord8(); }
    public static float glow(Interpolants i) { return 0.0; }
    public static float3 tinted(float3 albedo, float glow) { return albedo; }
    public static float3 passed(float3 color, float3 albedo) { return color * albedo; }
};

/// `prop_def_gbuff_multimat_translucent`.
public struct MultiMatTranslucentProp : IMultiMatTranslucent
{
    public static float4 set0(Interpolants i) { return i.texcoord7(); }
    public static float4 set1(Interpolants i) { return i.texcoord8(); }
    public static float glow(Interpolants i) { return 0.0; }
    public static float3 tinted(float3 albedo, float glow) { return albedo; }
    public static float3 passed(float3 color, float3 albedo) { return color; }
};

/// `*_multimat_emissive_translucent`: TEXCOORD7 is the object position; the glow
/// fades out a tenth of a unit below its distance from the bounds' top.
public struct MultiMatTranslucentEmissive : IMultiMatTranslucent
{
    public static float4 set0(Interpolants i) { return i.texcoord8(); }
    public static float4 set1(Interpolants i) { return i.texcoord9(); }
    public static float glow(Interpolants i)
    {
        float3 p = i.texcoord7().xyz;
        float top = actor::boundsMax().z;
        float below = top - p.z;
        float d = sqrt((p.x * p.x + p.y * p.y) + below * below) - top * 0.100000001;
        return mat(Emissive) * (1.0 - saturate(d * asfloat(0x411FFFFEu)));
    }
    public static float3 tinted(float3 albedo, float glow) { return lerp(albedo, mat(Color).xyz, glow * 3.0); }
    public static float3 passed(float3 color, float3 albedo) { return color; }
};

public struct EnvMultiMatTranslucent<L : IMultiMatTranslucent> : ITranslucentGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float4 set0 = L.set0(i), set1 = L.set1(i);
        float glow = L.glow(i);
        Surface s = env::multiMatLayers(sampleMap(albedo, set0.zw));
        s.albedo = L.tinted(s.albedo, glow);
        s.ao = sampleMap(ao, set1.xy).x;
        s.normal = unpackNormal(sampleMap(normal, set1.zw).xy);
        s.emission = glow;
        s.coverage = ditherVisible(i, ditherThreshold(i.position().xy));
        s.alpha = 1.0;
        return s;
    }

    public static float4 translucency(Surface s, Interpolants i)
    {
        float4 t = sampleMap(tex104, L.set0(i).xy);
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
        float4 uv01 = i.texcoord7();
        float4 m = sampleMap(albedo, uv01.xy);
        float3 n = unpackNormal(sampleMap(normal, i.texcoord8().xy).xy);
        float3 rim = tangentToView(max(n, 0.0), i);
        float f = saturate(pow(abs(dot(normalize(-i.viewPosition()), rim)), mat(FresnelPower)));
        float band = pow(1.0 - f, mat(FresnelOut)) * pow(f, mat(FresnelIn));
        float glow = saturate(mat(Value) * (mat(FresnelInverse) > 0.5 ? band : 1.0 - band));

        Surface s;
        s.albedo = lerp(mat(MultiMatAlbedo00).xyz, mat(MultiMatAlbedo01).xyz, m.x);
        s.roughness = lerp(mat(MultiMatRoughness00), mat(MultiMatRoughness01), m.x);
        s.metal = lerp(mat(MultiMatMetallic00), mat(MultiMatMetallic01), m.x);
        s.ao = sampleMap(ao, uv01.zw).x;
        s.normal = n;
        s.emission = glow * (1.0 / tex151.Sample(exposureSampler, float2(0.0, 0.0)).x);
        s.coverage = ditherVisible(i, ditherThreshold(i.position().xy));
        s.alpha = 1.0;
        return s;
    }
};
