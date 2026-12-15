// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `Hair_pbr_rnd`: the hair shading model on a mesh without tangents to its
// maps: the strand's bitangent comes from the screen derivatives (a cotangent
// frame around the normal map's normal), the colour runs root to tip (no
// middle colour), and the albedo map's red lights it.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

public struct EnvHairRnd : ID4ActorHairGraph
{
    public static D4ActorHair evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 t = i.viewTangent();
        float2 uv = i.texcoord7().xy;
        float grad = d4Sample(tex96, uv).x;
        float edge = saturate(abs(dot(normalize(-p), g)) / mat(HairEdgeMaskingAmount));
        float4 albedoMap = d4Sample(albedo, uv);
        float3 root = mat(HairRootColor).xyz;
        float3 hair = root - heroSmooth01(saturate(grad * 2.0)) * root;
        hair = lerp(hair, mat(HairTipColor).xyz, heroSmooth01(saturate((grad - 0.5) * 2.0)));
        float3 n = d4UnpackNormal(d4Sample(normal, i.texcoord9().zw).xy);

        float3 nn = normalize(n);
        float2 duv1 = d4DdxCoarse(uv), duv2 = d4DdyCoarse(uv);
        float3 dp2perp = cross(d4DdyCoarse(p), nn), dp1perp = cross(nn, d4DdxCoarse(p));
        float3 tangent = dp2perp * duv1.x + dp1perp * duv2.x;
        float3 bitangent = dp2perp * duv1.y + dp1perp * duv2.y;
        float scale = 1.0 / (sqrt(max(dot(tangent, tangent), dot(bitangent, bitangent))) + 0.00100000005);
        float noise = hairNoise(i.texcoord8().xy);

        D4ActorHair h;
        h.surface.albedo = hair * albedoMap.xyz;
        h.surface.roughness = hairRoughness(0.0);
        h.surface.metal = 0.0;
        h.surface.ao = 1.0;
        h.surface.viewNormal = n;
        h.surface.emission = d4Sample(albedo, i.texcoord8().zw).x * mat(EmissiveMultiplier) /
                             tex151.Sample(exposureSampler, float2(0.0, 0.0)).x;
        h.surface.visible = true;
        h.surface.alpha = (albedoMap.w * i.color0().x) * edge;
        h.strand = bitangent * (noise + 1.0) * scale + (noise + 0.219520003) * t.xyz;
        h.shading = hairShading(0.0627451017);
        h.shift = mat(HairHighlightShift) * 0.104719996;
        return h;
    }
};
