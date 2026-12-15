// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Neyrelle's cinematic programs (`IGC_NBB_1130_FX_neyrelle_*`): the IGC surface
// lerped from a second set by IGC Color Lerp, and a glow of two noises scrolled
// round the bounds' cylinder, masked and edged by maps of its own, that also
// tints the albedo.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// The two noises' UV: the angle round the bounds' z axis and the height down it
/// (TEXCOORD7 the object position), both scrolled and scaled by IGC_UV_ScaleX.
float2 neyrelleNoiseUv(float3 p)
{
    float3 u = (p - d4BoundsMin().xyz) / (d4BoundsMax().xyz - d4BoundsMin().xyz);
    float angle = atan2(u.y * 2.0 - 1.0, u.x * 2.0 - 1.0) * 0.159154937 + 0.5;
    return float2((angle + mat(Noise2UScrollSpeed) * d4Time()) * mat(IGCUVScaleX),
                  mat(IGCUVScaleX) * ((d4Time() * mat(Noise2VScrollSpeed) + 1.0) - u.z));
}

/// The glow: a mask (202) lerps IGCEmissiveMultiplier towards a quarter of
/// IGC_Emissive_Min by the noises, the sharp noise lifts it, an edge map (42)
/// shapes it, and EmissiveMultiplier scales it.
float neyrelleGlow(float3 p, float2 maskUv, float2 edgeUv)
{
    float2 uv = neyrelleNoiseUv(p);
    float sharp = pow(d4Sample(tex99, uv).x, 10.0);
    float noise = sharp + d4Sample(tex98, uv).x * 2.0;
    float m = d4Sample(tex202, maskUv).x;
    float glow = (m * (mat(IGCEmissiveMin) * 0.25 - mat(IGCEmissiveMultiplier))) * noise + mat(IGCEmissiveMultiplier) * m;
    return (mad(sharp, glow, glow) * pow(d4Sample(tex42, edgeUv).x, mat(IGCSCAEdgeEmissive))) * mat(EmissiveMultiplier);
}

/// The glow added to the lerped albedo, through a colour of (0.001687, 0, 1).
float3 neyrelleTinted(float3 second, float3 first, float k, float glow)
{
    return float3(mad(0.00168700004, glow, (first.x - second.x) * k + second.x), (first.y - second.y) * k + second.y,
                  (second.z + glow) + (first.z - second.z) * k);
}

/// `IGC_NBB_1130_FX_neyrelle_IGC_opaque_subsurface_pbr`.
public struct EnvIgcNeyrelleSubsurface : ID4TranslucentGraph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float k = mat(IGCColorLerp);
        float4 base = d4Sample(albedo, i.texcoord10().xy);
        float glow = neyrelleGlow(i.texcoord7().xyz, i.texcoord13().xy, i.texcoord12().zw);
        float3 second = d4UnpackNormal(d4Sample(tex51, i.texcoord11().xy).xy);

        D4Surface s;
        s.albedo = neyrelleTinted(d4Sample(tex43, i.texcoord13().zw).rgb, base.rgb, k, glow);
        s.roughness = d4IgcRoughness(i.texcoord8().xy);
        s.metal = d4Sample(metal, i.texcoord9().xy).x;
        s.ao = d4Sample(ao, i.texcoord10().zw).x;
        s.normal = lerp(second, d4IgcNormal(i.texcoord11().zw), k);
        s.emission = glow;
        s.coverage = d4DitherVisible(i, d4DitherThreshold(i.position().xy));
        s.alpha = base.a;
        return s;
    }

    public static float4 translucency(D4Surface s, D4Interpolants i)
    {
        float strength = saturate(max(d4Sample(tex104, i.texcoord12().xy).x * mat(TranslucencyIntensity),
                                      mat(TranslucencyMinimumBrightness)));
        bool on = d4Sample(tex145, i.texcoord9().zw).x > 0.5;
        return d4ThinTranslucency(on, d4Sample(tex11, i.texcoord14().xy).rgb * strength);
    }
};

/// `IGC_NBB_1130_FX_neyrelle_igc_character_gbuff_lit_pbr`: the two-sided IGC
/// character's three detail maps (EnvIgcCharacter2Sided's blend order) on sets of
/// its own, its normal and colour lerped from a second set, tinted, and the glow.
public struct EnvIgcNeyrelleCharacter : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float4 uv11 = i.texcoord11(), uv12 = i.texcoord12(), uv13 = i.texcoord13(), uv15 = i.texcoord15();
        float k = mat(IGCColorLerp);
        float3 m = d4Sample(tex54, uv13.xy).rgb;
        float r1 = (d4Sample(tex218, uv12.xy).x * 2.0 - 1.0) * mat(RoughnessIntensityDetailMap1) +
                   mat(RoughnessOffsetDetailMap1);
        float r2 = (d4Sample(tex219, uv12.zw).x * 2.0 - 1.0) * mat(RoughnessIntensityDetailMap2) +
                   mat(RoughnessOffsetDetailMap2);
        float r3 = (d4Sample(tex220, uv13.zw).x * 2.0 - 1.0) * mat(RoughnessIntensityDetailMap3) +
                   mat(RoughnessOffsetDetailMap3);
        float rough = saturate(((m.r * r1 + m.g * r2) + m.b * r3) + d4Sample(roughness, i.texcoord8().xy).x);

        float3 n = d4UnpackNormal(d4Sample(normal, uv11.xy).xy);
        float3 d1 = d4UnpackNormal(d4Sample(tex212, uv12.xy).xy);
        float3 d2 = d4UnpackNormal(d4Sample(tex213, uv12.zw).xy);
        float3 d3 = d4UnpackNormal(d4Sample(tex214, uv13.zw).xy);
        float z1 = (d1.z - 1.0) * m.r + 1.0;
        float k1 = mat(NormalIntensityDetailMap1) * m.r;
        float3 b1 = float3(n.xy * z1 + k1 * d1.xy * n.z, n.z * z1);
        float rs1 = rsqrt(dot(b1, b1));
        float n1z = rs1 * b1.z;
        float z2 = (d2.z - 1.0) * m.g + 1.0;
        float k2 = mat(NormalIntensityDetailMap2) * m.g;
        float3 b2 = float3(rs1 * z2 * b1.xy + k2 * d2.xy * n1z, n1z * z2);
        float rs2 = rsqrt(dot(b2, b2));
        float n2z = rs2 * b2.z;
        float z3 = (d3.z - 1.0) * m.b + 1.0;
        float k3 = mat(NormalIntensityDetailMap3) * m.b;
        float3 b3 = float3(b2.xy * z3 * rs2 + k3 * d3.xy * n2z, n2z * z3);
        float3 detailed = d4IgcTilt(normalize(b3), mat(IGCOverallNormalIntensity));
        float3 second = d4UnpackNormal(d4Sample(tex51, uv11.zw).xy);

        float glow = neyrelleGlow(i.texcoord7().xyz, uv15.xy, i.texcoord14().zw);
        float3 color = mat(IGCColorTint).xyz * lerp(d4Sample(tex43, uv15.zw).rgb, d4Sample(albedo, i.texcoord9().zw).rgb, k);

        D4ActorSurface s;
        s.albedo = float3(mad(0.00168700004, glow, color.x), color.y, color.z + glow);
        s.roughness = d4IgcContrast(rough);
        s.metal = d4Sample(metal, i.texcoord9().xy).x;
        s.ao = d4Sample(ao, i.texcoord10().zw).x;
        s.viewNormal = d4TangentToView(lerp(second, detailed, k), i);
        s.emission = glow;
        s.visible = true;
        s.alpha = 1.0;
        return s;
    }
};

/// Its translucency: the colour map (tex11) at a strength from the thickness map.
public struct IgcNeyrelleCharacterTranslucency : IActorTranslucency
{
    public static float3 color(D4Interpolants i)
    {
        float t = saturate(max(d4Sample(tex104, i.texcoord14().xy).x * mat(TranslucencyIntensity),
                               mat(TranslucencyMinimumBrightness)));
        return d4Sample(tex11, i.texcoord16().xy).rgb * t;
    }
    public static bool on(D4Interpolants i) { return d4Sample(tex145, i.texcoord10().xy).x > 0.5; }
};
