// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The vertex-animated props' directional blend (`prop_def_gbuff_blenddir_vertanim_banner_*`,
// `prop_def_gbuff_blenddir_vertAnim_vat_rigid_body_dynamic`): EnvPropBlendDir
// without the HSV shift, its maps on the animation's own UV sets.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// The world-dyed base under the layer, the brightness and Helltide after the
/// blend, and the props' hit flash.
D4Surface d4BlendDirPlain(D4Interpolants i, float2 uv, float2 layerUv, float2 maskUv, float2 aoUv)
{
    float4 base = d4Sample(albedo, uv);
    float3 n = d4UnpackNormal(d4Sample(normal, uv).xy);
    D4BlendLayer layer = d4BlendLayer(layerUv);
    float blend = d4BlendDirWeight(n, layer.albedo.w, i);

    float3 dyed = d4WorldDye(base.rgb, d4WorldPosition(i), d4ViewToWorld(i.viewNormal()), maskUv);
    float3 color = mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb;
    color = saturate(lerp(color, layer.albedo.rgb, blend) * mat(EnvAlbedoBrightness));

    float threshold = d4DitherThreshold(i.position().xy);
    D4Surface s;
    s.albedo = lerp(color, saturate(d4LumaRec709(color)), mat(EnvDoHelltideMods) * d4HelltideDesaturation());
    s.roughness = d4RoughnessLerp(lerp(d4Sample(roughness, uv).x, layer.roughness, blend), mat(EnvRoughnessLerp));
    s.metal = saturate(lerp(d4Sample(metal, uv).x, layer.metal, blend) * 1.20000005);
    s.ao = lerp(d4Sample(ao, aoUv).x, layer.ao, blend);
    s.normal = lerp(n, layer.normal, blend);
    s.emission = threshold <= 0.0 ? 0.00499999989 : 0.0;
    s.coverage = d4DitherVisible(i, threshold);
    s.alpha = base.a;
    d4PropHitFlashOn(s, i);
    return s;
}

/// The banner's sets: the base on TEXCOORD8.xy, the occlusion's two others on
/// TEXCOORD9, the layer and the dye's mask on TEXCOORD10.
public struct EnvPropBlendDirBanner : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float4 uv8 = i.texcoord8(), uv9 = i.texcoord9(), uv10 = i.texcoord10();
        return d4BlendDirPlain(i, uv8.xy, uv10.xy, uv10.zw, d4AoUv(uv8.xy, uv9.zw, uv9.xy));
    }
};

/// The props' sets in EnvBlendDir's places, on @p S.
public struct EnvPropBlendDirSets<S : IPropSets> : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float4 set0 = S.set0(i), set1 = S.set1(i);
        return d4BlendDirPlain(i, set0.xy, set1.zw, S.set2(i).xy, d4AoUv(set0.xy, set1.xy, set0.zw));
    }
};
