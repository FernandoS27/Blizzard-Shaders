// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_gbuff_custom_iridescence`: the props' world-dyed surface with a
// gradient laid on in the iridescent fresnel band. The gradient is read where a
// noise (on the second UV set, or around the bounds' z axis) and the fresnel
// itself shift it.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

#ifndef D4_MATTEX_IRIDESCENT_NOISE
#define D4_MATTEX_IRIDESCENT_NOISE 0
#endif

/// d4IridescentBand's fresnel before its clamp: the gradient rides it raw.
float d4IridescentFresnelRaw(float3 n, D4Interpolants i)
{
    float inv = saturate(ceil(mat(IridescentFresnelInverse)));
    float power = lerp(mat(IridescentFresnelPower), 0.330000013 / mat(IridescentFresnelPower), inv);
    float3 rimNormal = lerp(d4TangentToView(n, i), i.viewNormal(), mat(FresnelVertexNormalInfluence));
    return pow(1.0 - dot(normalize(normalize(-i.viewPosition())), normalize(rimNormal)), power);
}

/// d4IridescentBand from a fresnel already taken.
float d4IridescentBandAt(float fresnel)
{
    float inv = saturate(ceil(mat(IridescentFresnelInverse)));
    float f = saturate(fresnel);
    f = (f * -2.0 + 1.0) * inv + f;

    float cut = 1.0 - mat(IridescenceCutoff);
    float soft = cut * 0.5 * mat(IridescenceCutoffContrast);
    float width = (1.0 - mat(IridescenceCutoffContrast)) * cut;
    float a = saturate(((-1.0 - soft) + f) / width);
    float b = saturate((((soft - 1.0) + width) + f) / width);
    return (b * b) * (3.0 - b * 2.0) - (a * a) * (3.0 - a * 2.0);
}

public struct EnvPropCustomIridescence : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float2 uv0 = i.texcoord9().xy;
        float4 base = d4Sample(albedo, uv0);
        float2 uv = mat(StandardTextureUVType) == 0.0 ? uv0 : float2(0.0, 0.0);
        float3 n = d4UnpackNormal(d4Sample(normal, uv).xy);
        float3 dyed = d4WorldDye(base.rgb, d4WorldPosition(i), d4ViewToWorld(i.viewNormal()), i.texcoord11().xy);
        float3 color = mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb;

        // Type 1 wraps the noise around the bounds' z axis (TEXCOORD7 the object position).
        float2 gradientUv = i.texcoord8().xy;
        if (mat(CustomGradientIridescentUVType) == 1.0)
        {
            float3 f = (i.texcoord7().xyz - d4BoundsMin().xyz) / (d4BoundsMax().xyz - d4BoundsMin().xyz);
            gradientUv = float2(atan2(f.y * 2.0 - 1.0, f.x * 2.0 - 1.0) * 0.159154937 + 0.5, 1.0 - f.z);
        }
        float noise = d4Sample(tex98, d4MatTexTransform(D4_MATTEX_IRIDESCENT_NOISE, gradientUv)).x;
        float fresnel = d4IridescentFresnelRaw(n, i);
        float g = mat(GradientShiftStrength) * (noise * mat(GradientNoiseStrength) + fresnel);
        color = lerp(color, d4Sample(tex89, float2(g, g)).rgb, d4IridescentBandAt(fresnel) * mat(IridescentFresnelSlope));
        color = saturate(mat(EnvAlbedoBrightness) * color);

        float threshold = d4DitherThreshold(i.position().xy);

        D4Surface s;
        s.albedo = lerp(color, saturate(d4LumaRec709(color)), mat(EnvDoHelltideMods) * d4HelltideDesaturation());
        s.roughness = d4RoughnessLerp(d4Sample(roughness, uv).x, mat(EnvRoughnessLerp));
        s.metal = saturate(d4Sample(metal, uv).x * 1.20000005);
        s.ao = d4Sample(ao, d4AoUv(uv, i.texcoord10().zw, i.texcoord10().xy)).x;
        s.normal = n;
        s.emission = d4PropGlow(i.texcoord11().zw, threshold);
        s.coverage = d4DitherVisible(i, threshold);
        s.alpha = base.a;
        d4PropHitFlashOn(s, i);
        d4PropHitFlashOn(s, i);
        return s;
    }
};
