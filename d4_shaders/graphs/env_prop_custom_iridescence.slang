// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_gbuff_custom_iridescence`: the props' world-dyed surface with a
// gradient laid on in the iridescent fresnel band. The gradient is read where a
// noise (on the second UV set, or around the bounds' z axis) and the fresnel
// itself shift it.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

#ifndef D4_MATTEX_IRIDESCENT_NOISE
#define D4_MATTEX_IRIDESCENT_NOISE 0
#endif

namespace diablo4::env
{
/// iridescentBand's fresnel before its clamp: the gradient rides it raw.
float iridescentFresnelRaw(float3 normal, Interpolants i)
{
    float inv = asSwitch(mat(IridescentFresnelInverse));
    float power = lerp(mat(IridescentFresnelPower), 0.330000013 / mat(IridescentFresnelPower), inv);
    float3 rimNormal = lerp(tangentToView(normal, i), i.viewNormal(), mat(FresnelVertexNormalInfluence));
    return pow(1.0 - dot(normalize(normalize(-i.viewPosition())), normalize(rimNormal)), power);
}

/// iridescentBand from a fresnel already taken.
float iridescentBandAt(float fresnel)
{
    float inv = asSwitch(mat(IridescentFresnelInverse));
    float f = saturate(fresnel);
    f = invertBy(f, inv);

    float cut = 1.0 - mat(IridescenceCutoff);
    float soft = cut * 0.5 * mat(IridescenceCutoffContrast);
    float width = (1.0 - mat(IridescenceCutoffContrast)) * cut;
    float a = saturate(((-1.0 - soft) + f) / width);
    float b = saturate((((soft - 1.0) + width) + f) / width);
    return smoothCurve(b) - smoothCurve(a);
}
} // namespace diablo4::env

public struct EnvPropCustomIridescence : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float2 uv0 = i.texcoord9().xy;
        float4 base = sampleMap(albedo, uv0);
        float2 uv = mat(StandardTextureUVType) == UvSet.First ? uv0 : float2(0.0, 0.0);
        float3 n = unpackNormal(sampleMap(normal, uv).xy);
        float3 dyed = env::worldDyed(base.rgb, worldPosition(i), viewToWorld(i.viewNormal()), i.texcoord11().xy);
        float3 color = mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb;

        // Type 1 wraps the noise around the bounds' z axis (TEXCOORD7 the object position).
        float2 gradientUv = i.texcoord8().xy;
        if (mat(CustomGradientIridescentUVType) == MapUv.BoundsCylinder)
        {
            float3 f = (i.texcoord7().xyz - actor::boundsMin().xyz) / (actor::boundsMax().xyz - actor::boundsMin().xyz);
            gradientUv = float2(angleTurns(f.y * 2.0 - 1.0, f.x * 2.0 - 1.0), 1.0 - f.z);
        }
        float noise = sampleMap(tex98, matTexTransform(D4_MATTEX_IRIDESCENT_NOISE, gradientUv)).x;
        float fresnel = env::iridescentFresnelRaw(n, i);
        float g = mat(GradientShiftStrength) * (noise * mat(GradientNoiseStrength) + fresnel);
        color = lerp(color, sampleMap(tex89, float2(g, g)).rgb, env::iridescentBandAt(fresnel) * mat(IridescentFresnelSlope));
        color = saturate(mat(EnvAlbedoBrightness) * color);

        float threshold = ditherThreshold(i.position().xy);

        Surface s;
        s.albedo = helltideDesaturate(color);
        s.roughness = roughnessLerp(sampleMap(roughness, uv).x, mat(EnvRoughnessLerp));
        s.metal = boostedMetal(sampleMap(metal, uv).x);
        s.ao = sampleMap(ao, env::occlusionUv(uv, i.texcoord10().zw, i.texcoord10().xy)).x;
        s.normal = n;
        s.emission = env::propGlow(i.texcoord11().zw, threshold);
        s.coverage = ditherVisible(i, threshold);
        s.alpha = base.a;
        env::propHitFlashOn(s, i);
        env::propHitFlashOn(s, i);
        return s;
    }
};
