// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The in-game cinematics' props (`IGC_opaque_subsurface_pbr`, its
// `_LSC_2080` variant and `IGC_emissive_eyeControl`): plain PBR maps, a
// normal and roughness the material scales, and light passing through where
// a mask says.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// Which UV set each of an IGC program's maps reads (the programs differ).
public interface IIgcLayout
{
    static float2 albedoUv(D4Interpolants i);
    static float2 emissiveUv(D4Interpolants i);
    static float2 thicknessUv(D4Interpolants i);
    static float2 translucencyUv(D4Interpolants i);
    static float2 translucencyMaskUv(D4Interpolants i);
}

public struct IgcLayoutStandard : IIgcLayout
{
    public static float2 albedoUv(D4Interpolants i) { return i.texcoord8().zw; }
    public static float2 emissiveUv(D4Interpolants i) { return i.texcoord10().zw; }
    public static float2 thicknessUv(D4Interpolants i) { return i.texcoord11().xy; }
    public static float2 translucencyUv(D4Interpolants i) { return i.texcoord11().zw; }
    public static float2 translucencyMaskUv(D4Interpolants i) { return i.texcoord9().zw; }
};

/// `_LSC_2080`: its vertex animation's sets push the maps' up.
public struct IgcLayoutAnimated : IIgcLayout
{
    public static float2 albedoUv(D4Interpolants i) { return i.texcoord9().zw; }
    public static float2 emissiveUv(D4Interpolants i) { return i.texcoord12().zw; }
    public static float2 thicknessUv(D4Interpolants i) { return i.texcoord13().xy; }
    public static float2 translucencyUv(D4Interpolants i) { return i.texcoord13().zw; }
    public static float2 translucencyMaskUv(D4Interpolants i) { return i.texcoord8().zw; }
};

/// @p n's tilt scaled by @p k.
float3 d4IgcTilt(float3 n, float k)
{
    return float3(n.x * k, n.y * k, (n.z - 1.0) * k + 1.0);
}

/// The IGC normal map, its tilt scaled by IGCNormalIntensity.
float3 d4IgcNormal(float2 uv)
{
    return d4IgcTilt(d4UnpackNormal(d4Sample(normal, uv).xy), mat(IGCNormalIntensity));
}

/// A roughness's contrast about 0.5, then its level.
float d4IgcContrast(float r)
{
    return mat(IGCRoughnessIntensity) * saturate(mat(IGCRoughnessContrast) * (r - 0.5) + 0.5);
}

/// The IGC roughness map, its contrast and level.
float d4IgcRoughness(float2 uv) { return d4IgcContrast(d4Sample(roughness, uv).x); }

/// The IGC surface: the maps as they are (metal unscaled), the normal map's
/// tilt scaled by IGCNormalIntensity, the roughness's contrast and level, and
/// a translucency colour (tex11) at a strength from a thickness map the blue
/// noise dithers, where tex145 marks it.
public struct EnvIgc<L : IIgcLayout> : ID4TranslucentGraph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float4 base = d4Sample(albedo, L.albedoUv(i));
        float threshold = d4DitherThreshold(i.position().xy);

        D4Surface s;
        s.albedo = base.rgb;
        s.roughness = d4IgcRoughness(i.texcoord7().xy);
        s.metal = d4Sample(metal, i.texcoord8().xy).x;
        s.ao = d4Sample(ao, i.texcoord9().xy).x;
        s.normal = d4IgcNormal(i.texcoord10().xy);
        s.emission = d4Sample(tex86, L.emissiveUv(i)).x * mat(EmissiveMultiplier);
        s.coverage = d4DitherVisible(i, threshold);
        s.alpha = base.a;
        return s;
    }

    public static float4 translucency(D4Surface s, D4Interpolants i)
    {
        float noise = 0.0299999993 - d4DitherNoise(i.position().xy) * 0.119999997;
        float strength = saturate(max(mat(TranslucencyIntensity) * (noise + d4Sample(tex104, L.thicknessUv(i)).x),
                                      mat(TranslucencyMinimumBrightness)));
        bool on = d4Sample(tex145, L.translucencyMaskUv(i)).x > 0.5;
        return d4ThinTranslucency(on, d4Sample(tex11, L.translucencyUv(i)).rgb * strength);
    }
};

/// The IGC actors (`igc_actor_gbuff_lit_pbr`): the IGC maps on an actor's UV
/// sets, @p color scaled by ColorIntensity, the emissive map on either set.
D4Surface d4IgcActor(D4Interpolants i, float3 color, float emissiveScale)
{
    float4 uv01 = i.texcoord9(), uv23 = i.texcoord10();
    float2 emissiveUv = mat(ZSwitchUVsetsEmissive) == 1.0 ? i.texcoord8().xy : i.texcoord7().xy;
    D4Surface s;
    s.albedo = saturate(color * mat(ColorIntensity));
    s.roughness = d4IgcRoughness(i.texcoord7().xy);
    s.metal = d4Sample(metal, uv01.xy).x;
    s.ao = d4Sample(ao, uv23.xy).x;
    s.normal = d4IgcNormal(uv23.zw);
    s.emission = d4Sample(tex86, emissiveUv).x * emissiveScale;
    s.coverage = 1.0;
    s.alpha = 1.0;
    return s;
}

public struct EnvIgcActor : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        return d4IgcActor(i, d4Sample(albedo, i.texcoord9().zw).rgb, mat(EmissiveMultiplier));
    }
};

/// The colour picker: the albedo towards `color` by ColorLerp, the emissive map as it is.
public struct EnvIgcActorColorPicker : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        return d4IgcActor(i, lerp(d4Sample(albedo, i.texcoord9().zw).rgb, mat(Color).xyz, mat(ColorLerp)), 1.0);
    }
};

/// `igc_character_gbuff_lit_pbr`: a character's maps with three detail maps a
/// mask's channels lay on, each adding to the roughness and tilting the normal
/// (its depth eased in by the mask) before the overall IGC tilt and contrast.
public struct EnvIgcCharacter : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float4 uv8 = i.texcoord8(), uv9 = i.texcoord9(), uv10 = i.texcoord10(), uv11 = i.texcoord11(),
               uv12 = i.texcoord12();
        float3 m = d4Sample(tex54, uv11.zw).rgb;
        float r1 = (d4Sample(tex218, uv10.zw).x * 2.0 - 1.0) * mat(RoughnessIntensityDetailMap1) +
                   mat(RoughnessOffsetDetailMap1);
        float r2 = (d4Sample(tex219, uv11.xy).x * 2.0 - 1.0) * mat(RoughnessIntensityDetailMap2) +
                   mat(RoughnessOffsetDetailMap2);
        float r3 = (d4Sample(tex220, uv12.xy).x * 2.0 - 1.0) * mat(RoughnessIntensityDetailMap3) +
                   mat(RoughnessOffsetDetailMap3);
        float rough = saturate(((m.r * r1 + m.g * r2) + m.b * r3) + d4Sample(roughness, i.texcoord7().xy).x);

        // Each blend leaves its normal unnormalised; the next takes it through its rsqrt.
        float3 n = d4UnpackNormal(d4Sample(normal, uv10.xy).xy);
        float3 d1 = d4UnpackNormal(d4Sample(tex212, uv10.zw).xy);
        float3 d2 = d4UnpackNormal(d4Sample(tex213, uv11.xy).xy);
        float3 d3 = d4UnpackNormal(d4Sample(tex214, uv12.xy).xy);
        float z1 = (d1.z - 1.0) * m.r + 1.0;
        float k1 = mat(NormalIntensityDetailMap1) * m.r;
        float3 b1 = float3(n.xy * z1 + k1 * d1.xy * n.z, n.z * z1);
        float rs1 = rsqrt(dot(b1, b1));
        float n1z = rs1 * b1.z;
        float z2 = (d2.z - 1.0) * m.g + 1.0;
        float k2 = mat(NormalIntensityDetailMap2) * m.g;
        float3 b2 = float3(b1.xy * z2 * rs1 + k2 * d2.xy * n1z, n1z * z2);
        float rs2 = rsqrt(dot(b2, b2));
        float n2z = rs2 * b2.z;
        float z3 = (d3.z - 1.0) * m.b + 1.0;
        float k3 = mat(NormalIntensityDetailMap3) * m.b;
        float3 b3 = float3(rs2 * z3 * b2.xy + k3 * d3.xy * n2z, n2z * z3);

        D4ActorSurface s;
        s.albedo = mat(IGCColorTint).xyz * d4Sample(albedo, uv9.zw).rgb;
        s.roughness = d4IgcContrast(rough);
        s.metal = d4Sample(metal, uv8.xy).x;
        s.ao = d4Sample(ao, uv9.xy).x + mat(AOReduction);
        s.viewNormal = d4TangentToView(d4IgcTilt(normalize(b3), mat(IGCOverallNormalIntensity)), i);
        s.emission = 0.0;
        s.visible = true;
        s.alpha = 1.0;
        return s;
    }
};

/// The character's translucency: a colour map (tex11) at a strength from a
/// thickness map the blue noise dithers, where tex145 marks it.
public struct IgcCharacterTranslucency : IActorTranslucency
{
    public static float3 color(D4Interpolants i)
    {
        float noise = 0.0299999993 - d4DitherNoise(i.position().xy) * 0.119999997;
        float t = saturate(max(mat(TranslucencyIntensity) * (noise + d4Sample(tex104, i.texcoord12().zw).x),
                               mat(TranslucencyMinimumBrightness)));
        return d4Sample(tex11, i.texcoord13().xy).rgb * t;
    }
    public static bool on(D4Interpolants i) { return d4Sample(tex145, i.texcoord8().zw).x > 0.5; }
};
