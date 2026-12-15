// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_gbuff_basic_vtexMask`: the props' world-dyed surface with the
// terrain's virtual texture laid on where a painted mask says, when the draw
// has one. COLOR0.x is the vertex occlusion and COLOR1.x the fade.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

public struct EnvPropVtexMask : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float4 uv23 = i.texcoord8();
        float4 base = d4Sample(albedo, uv23.xy);
        float2 uv = mat(StandardTextureUVType) == 0.0 ? uv23.xy : float2(0.0, 0.0);
        float3 dyed = d4WorldDye(base.rgb, d4WorldPosition(i), d4ViewToWorld(i.viewNormal()), i.texcoord9().zw);
        float3 c = mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb;
        float blend = saturate(d4Sample(worldDyeMask, i.texcoord7().xy).x);
        bool vtexOn = d4VirtualTexture().w > 0.0;

        // The virtual texture: the mip from its UV's footprint, the two around it blended.
        float2 vtUv = saturate(mul(float2x4(d4VirtualTextureU(), d4VirtualTextureV()), float4(i.viewPosition(), 1.0)));
        float2 scaled = vtUv * d4VirtualTexture().xy;
        float2 g = d4GradientScale();
        float2 dx = g.x * d4DdxCoarse(scaled), dy = g.y * d4DdyCoarse(scaled);
        float lod = max(max(0.0, log2(min(dot(dx, dx), dot(dy, dy))) * 0.5), 0.0);
        float mipBlend = frac(lod);
        D4VirtualTexel fine = d4VirtualTexel(vtUv, trunc(lod)), coarse = d4VirtualTexel(vtUv, trunc(lod) + 1.0);

        float3 vtColor = lerp(d4CacheAlbedo(fine.albedo), d4CacheAlbedo(coarse.albedo), mipBlend);
        float3 color = saturate(mat(EnvAlbedoBrightness) * (vtexOn ? lerp(c, vtColor, blend) : c));
        float3 vn = mul((float3x3)d4View(), d4CacheNormal(lerp(fine.normal, coarse.normal, mipBlend)));
        float4 t = i.viewTangent();
        float3 vt = mul(float3x3(t.xyz, cross(i.viewNormal(), t.xyz) * t.w, i.viewNormal()), vn);
        float3 n = d4UnpackNormal(d4Sample(normal, uv).xy);
        float2 roughMetal = lerp(fine.roughMetal, coarse.roughMetal, mipBlend);
        float aoMap = d4Sample(ao, d4AoUv(uv, i.texcoord9().xy, uv23.zw)).x;
        float rough = d4Sample(roughness, uv).x, metalMap = d4Sample(metal, uv).x;
        float occlusion = vtexOn ? lerp(aoMap, lerp(fine.flagsAo.y, coarse.flagsAo.y, mipBlend), blend) : aoMap;
        float threshold = d4DitherThreshold(i.position().xy);

        D4Surface s;
        s.albedo = lerp(color, saturate(d4LumaRec709(color)), mat(EnvDoHelltideMods) * d4HelltideDesaturation());
        s.roughness = d4RoughnessLerp(vtexOn ? lerp(rough, roughMetal.x, blend) : rough, mat(EnvRoughnessLerp));
        s.metal = saturate((vtexOn ? lerp(metalMap, roughMetal.y, blend) : metalMap) * 1.20000005);
        s.ao = mat(EnableAppearanceVAO) > 0.5 ? min(occlusion, i.color0().x) : occlusion;
        s.normal = vtexOn ? lerp(n, vt, blend) : n;
        s.emission = d4PropGlow(i.texcoord10().xy, threshold);
        s.coverage = i.color1().x >= threshold ? 1.0 : 0.0;
        s.alpha = base.a;
        return s;
    }
};
