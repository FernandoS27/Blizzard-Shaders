// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_gbuff_basic_vtexMask`: the props' world-dyed surface with the
// terrain's virtual texture laid on where a painted mask says, when the draw
// has one. COLOR0.x is the vertex occlusion and COLOR1.x the fade.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

public struct EnvPropVtexMask : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float4 uv23 = i.texcoord8();
        float4 base = sampleMap(albedo, uv23.xy);
        float2 uv = mat(StandardTextureUVType) == UvSet.First ? uv23.xy : float2(0.0, 0.0);
        float3 dyed = env::worldDyed(base.rgb, worldPosition(i), viewToWorld(i.viewNormal()), i.texcoord9().zw);
        float3 c = mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb;
        float blend = saturate(sampleMap(worldDyeMask, i.texcoord7().xy).x);
        bool vtexOn = appearance::virtualTexture().w > 0.0;

        // The virtual texture: the mip from its UV's footprint, the two around it blended.
        float2 vtUv = saturate(mul(float2x4(appearance::virtualTextureU(), appearance::virtualTextureV()), float4(i.viewPosition(), 1.0)));
        float2 scaled = vtUv * appearance::virtualTexture().xy;
        float2 g = scene::gradientScale();
        float2 dx = g.x * ddxCoarse(scaled), dy = g.y * ddyCoarse(scaled);
        float lod = max(max(0.0, log2(min(dot(dx, dx), dot(dy, dy))) * 0.5), 0.0);
        float mipBlend = frac(lod);
        env::VirtualTexel fine = env::virtualTexel(vtUv, trunc(lod)), coarse = env::virtualTexel(vtUv, trunc(lod) + 1.0);

        float3 vtColor = lerp(env::cacheAlbedo(fine.albedo), env::cacheAlbedo(coarse.albedo), mipBlend);
        float3 color = saturate(mat(EnvAlbedoBrightness) * (vtexOn ? lerp(c, vtColor, blend) : c));
        float3 vn = mul((float3x3)scene::view(), env::cacheNormal(lerp(fine.normal, coarse.normal, mipBlend)));
        float3 tanView = viewToTangent(vn, i);
        float3 n = unpackNormal(sampleMap(normal, uv).xy);
        float2 roughMetal = lerp(fine.roughMetal, coarse.roughMetal, mipBlend);
        float aoMap = sampleMap(ao, env::occlusionUv(uv, i.texcoord9().xy, uv23.zw)).x;
        float rough = sampleMap(roughness, uv).x, metalMap = sampleMap(metal, uv).x;
        float occlusion = vtexOn ? lerp(aoMap, lerp(fine.flagsAo.y, coarse.flagsAo.y, mipBlend), blend) : aoMap;
        float threshold = ditherThreshold(i.position().xy);

        Surface s;
        s.albedo = helltideDesaturate(color);
        s.roughness = roughnessLerp(vtexOn ? lerp(rough, roughMetal.x, blend) : rough, mat(EnvRoughnessLerp));
        s.metal = boostedMetal(vtexOn ? lerp(metalMap, roughMetal.y, blend) : metalMap);
        s.ao = mat(EnableAppearanceVAO) > 0.5 ? min(occlusion, i.color0().x) : occlusion;
        s.normal = vtexOn ? lerp(n, tanView, blend) : n;
        s.emission = env::propGlow(i.texcoord10().xy, threshold);
        s.coverage = i.color1().x >= threshold ? 1.0 : 0.0;
        s.alpha = base.a;
        return s;
    }
};
