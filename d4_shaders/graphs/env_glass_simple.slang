// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_glass_simple`: the world-dyed albedo turning to the
// emissive colour where the glass map is clear of metal, glowing there and in
// the flicker, and passing light through.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// How much of a texel is glass: the glass map squared, where it isn't metal.
float d4GlassSimple(D4Interpolants i)
{
    bool standard = mat(StandardTextureUVType) == 0.0;
    float g = d4Sample(tex108, i.texcoord8().xy).x;
    return g * g * (1.0 - d4Sample(metal, standard ? i.texcoord8().xy : i.texcoord7().xy).x);
}

/// RT2.y packs the specular reflectance (the glass's share of it) under the
/// metal; the normal is scaled by EnvNormalIntensity.
public struct EnvGlassSimple : ID4ViewTranslucentGraph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        bool standard = mat(StandardTextureUVType) == 0.0;
        float4 uv01 = i.texcoord7(), uv23 = i.texcoord8();
        float4 base = d4Sample(albedo, uv23.xy);
        float m = d4Sample(metal, standard ? uv23.xy : uv01.xy).x;
        float glass = d4GlassSimple(i);
        float3 dyed = d4WorldDye(base.rgb, d4WorldPosition(i), d4ViewToWorld(i.viewNormal()), i.texcoord10().zw);
        float3 color = mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb;
        float flicker = mat(EnvStaticUseFlicker) > 0.5 ? d4EnvFlicker(i.texcoord12().x) : 0.0;

        float k = mat(EnvNormalIntensity);
        float3 n = d4UnpackNormal(d4Sample(normal, standard ? uv23.xy : i.texcoord9().zw).xy);
        n = float3(n.x * k, n.y * k, (n.z - 1.0) * k + 1.0);
        float4 t = i.viewTangent();
        float3 bitangent = cross(i.viewNormal(), t.xyz) * t.w;
        float spec = (mat(SpecularReflectance) - 0.5) * glass + 0.5;
        float glow = flicker * (1.0 - m) + (mat(EmissiveMultiplier) * glass) * d4Sample(tex86, i.texcoord10().xy).x;

        D4Surface s;
        s.albedo = lerp(color, mat(EmissiveColor).xyz, glass);
        s.roughness = d4Sample(roughness, standard ? uv23.xy : i.texcoord11().xy).x;
        s.metal = round(spec * 31.0) * 0.00392156886 + round(m * 7.0) * 0.125490203;
        s.ao = d4Sample(ao, d4AoUv(standard ? uv23.xy : uv01.zw, uv23.zw, i.texcoord9().xy)).x;
        s.normal = mul(n, float3x3(t.xyz, bitangent, i.viewNormal()));
        s.emission = (1.0 / tex151.Sample(exposureSampler, float2(0.0, 0.0)).x) * glow;
        s.coverage = d4DitherVisible(i, d4DitherThreshold(i.position().xy));
        s.alpha = saturate(mat(EnvAlphaBias) + base.a);
        return s;
    }

    /// Mostly glass passes the translucency colour; RT1.w stays 0.
    public static float4 translucency(D4Surface s, D4Interpolants i)
    {
        float4 w = float4(0.0, 0.0, 0.0, 0.0);
        if (d4GlassSimple(i) > 0.5)
            w = d4ClearLight(mat(TranslucencyIntensity) * mat(TranslucencyColor).xyz);
        return w;
    }
};
