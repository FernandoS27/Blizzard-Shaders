// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_gbuff_blenddir_dissolve`: the directional blend (world dye, no
// HSV shift, no hit flash) under the props' dissolve and its edge.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// d4DissolveDirection, its world sphere summed in this program's order.
float d4DissolveDirectionSummed(D4Interpolants i)
{
    float3 p = float3(0.0, 0.0, 0.0);
    if (mat(DirectionalDissolveSpace) == 0.0)
    {
        p = (i.texcoord7().xyz - d4BoundsMin().xyz) / (d4BoundsMax().xyz - d4BoundsMin().xyz);
    }
    else if (mat(DirectionalDissolveSpace) == 1.0)
    {
        float4x4 m = d4InverseView();
        float4 sphere = i.texcoord8();
        float3 translation = float3(m[0].w, m[1].w, m[2].w);
        p = (((translation + sphere.w) + mul((float3x3)m, i.viewPosition())) - sphere.xyz) / (sphere.w * 2.0);
    }
    float3 dir = float3(mat(EnvDirX), mat(EnvDirY), mat(EnvDirZ));
    return saturate(abs(dot(p, dir)));
}

/// d4Dissolve over d4DissolveDirectionSummed.
D4Dissolve d4DissolveSummed(D4Interpolants i, float2 mapUv)
{
    D4Dissolve d;
    d.value = lerp(1.0, d4Sample(tex19, mapUv).x, mat(AlphaTextureDissolveContribution));
    if (mat(EnvUseDirectionalDissolve) > 0.5)
    {
        float along = d4DissolveDirectionSummed(i);
        along = mat(EnvFlipDirection) > 0.5 ? 1.0 - along : along;
        d.value = lerp(1.0, along, mat(DirectionalDissolveContribution)) * d.value;
    }
    float run = saturate(d4AppearanceAge() * mat(Speed));
    if (mat(DissolveAnimationMethod) == 1.0)
        run = mat(AlphaDissolve);
    d.progress = mat(EnvUseFadeIn) > 0.5 ? run : 1.0 - run;
    return d;
}

public struct EnvPropBlendDirDissolve : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float4 uv01 = i.texcoord9(), uv23 = i.texcoord10(), uv45 = i.texcoord11();
        float4 base = d4Sample(albedo, uv01.xy);
        float3 n = d4UnpackNormal(d4Sample(normal, uv01.xy).xy);
        D4BlendLayer layer = d4BlendLayer(uv23.zw);
        float blend = d4BlendDirWeight(n, layer.albedo.w, i);
        D4Dissolve d = d4DissolveSummed(i, uv45.xy);
        float keep = d.value < d.progress ? 1.0 : 0.0;
        float edge = saturate((d.progress - d.value) * mat(DissolveEdgeHarshness));

        float3 dyed = d4WorldDye(base.rgb, d4WorldPosition(i), d4ViewToWorld(i.viewNormal()), uv45.zw);
        float3 color = mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb;
        color = saturate(lerp(color, layer.albedo.rgb, blend) * mat(EnvAlbedoBrightness));
        color = lerp(color, saturate(d4LumaRec709(color)), mat(EnvDoHelltideMods) * d4HelltideDesaturation());
        float3 edgeColor = mat(AlphaDissolveEdgeColor).xyz;
        if (mat(DissolveEdgeColorMode) == 1.0)
        {
            float2 at = float2(1.0 - edge, mat(AlphaDissolveEdgeColorGradientV));
            float2 g = d4GradientScale();
            edgeColor = tex89.SampleGrad(gradientSampler, at, d4DdxCoarse(at) * g.x, d4DdyCoarse(at) * g.y).xyz;
        }

        bool edgeOn = mat(UseDissolveEdge) > 0.5;
        float threshold = d4DitherThreshold(i.position().xy);
        float faint = threshold <= 0.0 ? 0.00499999989 : 0.0;
        float emission = edgeOn ? mat(DissolveEmissiveIntensity) * (1.0 - edge) + faint : faint;

        D4Surface s;
        s.albedo = edgeOn ? lerp(edgeColor, color, edge) : color;
        s.roughness = d4RoughnessLerp(lerp(d4Sample(roughness, uv01.xy).x, layer.roughness, blend), mat(EnvRoughnessLerp));
        s.metal = saturate(lerp(d4Sample(metal, uv01.xy).x, layer.metal, blend) * 1.20000005);
        s.ao = lerp(d4Sample(ao, d4AoUv(uv01.xy, uv23.xy, uv01.zw)).x, layer.ao, blend);
        s.normal = lerp(n, layer.normal, blend);
        s.emission = mat(ExposureCompensationEnabled) > 0.5 ? d4Unexposed(emission) : emission;
        s.coverage = d4DitherVisible(i, threshold) * keep;
        s.alpha = lerp(1.0, base.a, mat(EnvColorTextureAlphaInfluence)) * keep;
        return s;
    }
};
