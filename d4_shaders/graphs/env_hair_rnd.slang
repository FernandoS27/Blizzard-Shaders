// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `Hair_pbr_rnd`: the hair shading model on a mesh without tangents to its
// maps: the strand's bitangent comes from the screen derivatives (a cotangent
// frame around the normal map's normal), the colour runs root to tip (no
// middle colour), and the albedo map's red lights it.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

public struct EnvHairRnd : actor::IHairGraph
{
    public static actor::Hair evaluate(Interpolants i)
    {
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 t = i.viewTangent();
        float2 uv = i.texcoord7().xy;
        float grad = sampleMap(tex96, uv).x;
        float edge = saturate(abs(dot(normalize(-viewPos), geomNormal)) / mat(HairEdgeMaskingAmount));
        float4 albedoMap = sampleMap(albedo, uv);
        float3 root = mat(HairRootColor).xyz;
        float3 hair = root - smoothCurve(saturate(grad * 2.0)) * root;
        hair = lerp(hair, mat(HairTipColor).xyz, smoothCurve(saturate((grad - 0.5) * 2.0)));
        float3 n = unpackNormal(sampleMap(normal, i.texcoord9().zw).xy);

        float3 nn = normalize(n);
        float2 duv1 = ddxCoarse(uv), duv2 = ddyCoarse(uv);
        float3 dp2perp = cross(ddyCoarse(viewPos), nn), dp1perp = cross(nn, ddxCoarse(viewPos));
        float3 tangent = dp2perp * duv1.x + dp1perp * duv2.x;
        float3 bitangent = dp2perp * duv1.y + dp1perp * duv2.y;
        float scale = 1.0 / (sqrt(max(dot(tangent, tangent), dot(bitangent, bitangent))) + 0.00100000005);
        float noise = hairNoise(i.texcoord8().xy);

        actor::Hair h;
        h.surface.albedo = hair * albedoMap.xyz;
        h.surface.roughness = hairRoughness(0.0);
        h.surface.metal = 0.0;
        h.surface.ao = 1.0;
        h.surface.viewNormal = n;
        h.surface.emission = sampleMap(albedo, i.texcoord8().zw).x * mat(EmissiveMultiplier) /
                             tex151.Sample(exposureSampler, float2(0.0, 0.0)).x;
        h.surface.visible = true;
        h.surface.alpha = (albedoMap.w * i.color0().x) * edge;
        h.strand = bitangent * (noise + 1.0) * scale + (noise + 0.219520003) * t.xyz;
        h.shading = hairShading(0.0627451017);
        h.shift = actor::hairShift();
        return h;
    }
};
