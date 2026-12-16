// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The in-game cinematics' translucent characters (`IGC_opaque_subsurface_pbr_FullPrecision`):
// three scalar maps, each on its own turned, moved and scaled UV, step on and tint the
// albedo toward a blood colour and bend the normal by their own normal maps.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

// The second and third scalar maps (the first is 45).
#ifdef D4_VK_BINDINGS
#define D4_IGC_SCALAR_ROLE(id) \
    [[vk::binding(D4_VK_T_tex##id, 1)]] Texture2D<float4> tex##id : register(D4_T_tex##id);
#else
#define D4_IGC_SCALAR_ROLE(id) \
    Texture2D<float4> tex##id : register(D4_T_tex##id);
#endif
#ifndef D4_T_tex216
#define D4_T_tex216 t0
#endif
#ifndef D4_T_tex217
#define D4_T_tex217 t0
#endif
D4_IGC_SCALAR_ROLE(216)
D4_IGC_SCALAR_ROLE(217)

/// TEXCOORD18's xy about its centre, moved by @p offset, scaled by @p scale and turned by
/// @p degrees.
float2 igcScalarUv(float2 uv, float2 offset, float2 scale, float degrees)
{
    float angle = degrees * asfloat(0x3C8EFA36u); // the game's degrees to radians, an ulp above the nearest
    float2 centred = float2(scale.x * ((uv.x - 0.5) + offset.x), scale.y * ((uv.y - 0.5) + offset.y));
    float sinA = sin(angle), cosA = cos(angle);
    return float2(dot(centred, float2(cosA, -sinA)) + 0.5, dot(centred, float2(sinA, cosA)) + 0.5);
}

/// A tangent-space normal from a map's xy.
float3 igcUnpack(float4 texel)
{
    float2 n = texel.xy * 2.0 - 1.0;
    return float3(n, d4NormalZ(n));
}

/// The translucency map, kept above a floor, tints the colour map (TEXCOORD17) where the
/// subsurface mask is set.
public struct IgcTranslucency : IActorTranslucency
{
    public static float3 color(D4Interpolants i)
    {
        float strength = saturate(max(d4Sample(tex104, i.texcoord16().zw).x * mat(TranslucencyIntensity),
                                      mat(TranslucencyMinimumBrightness)));
        return d4Sample(tex11, i.texcoord17().xy).xyz * strength;
    }
    public override static bool on(D4Interpolants i) { return d4Sample(tex145, i.texcoord13().zw).x > 0.5; }
};

/// Metal and albedo in TEXCOORD12, AO and the subsurface mask in 13, the normal and the
/// first detail set in 14, the second and third in 15, the dye mask in 16; the scalar
/// layers on 18. The specular level, more where the blood covers, rides in RT2.y.
public struct IgcSubsurface : ID4ActorSpecularGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i, out float specular)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float2 uvScalar = i.texcoord18().xy;

        // The scalar layers: each steps on past its frame; the first, by the material's
        // choice, also ramps; their remaps weigh the blood colour.
        float2 uv1 = igcScalarUv(uvScalar, float2(mat(IGCUVPositionX), mat(IGCUVPositionY)),
                                 float2(mat(IGCUVScaleX), mat(IGCUVScaleY)), mat(IGCUVRotate));
        float2 uv2 = igcScalarUv(uvScalar, float2(mat(IGCUVPositionX2), mat(IGCUVPositionY2)),
                                 float2(mat(IGCUVScaleX2), mat(IGCUVScaleY2)), mat(IGCUVRotate2));
        float2 uv3 = igcScalarUv(uvScalar, float2(mat(IGCUVPositionX3), mat(IGCUVPositionY3)),
                                 float2(mat(IGCUVScaleX3), mat(IGCUVScaleY3)), mat(IGCUVRotate3));
        float scalar1 = d4SampleWith(tex45, uvNoiseSampler, uv1).x;
        float scalar2 = d4SampleWith(tex216, uvNoiseSampler, uv2).x;
        float scalar3 = d4SampleWith(tex217, uvNoiseSampler, uv3).x;
        float step1 = mat(IGCScalarFrame) < scalar1 ? 1.0 : 0.0;
        float step2 = mat(IGCScalarFrame2) < scalar2 ? 1.0 : 0.0;
        float step3 = mat(IGCScalarFrame3) < scalar3 ? 1.0 : 0.0;
        float remap1 = saturate((scalar1 - mat(IGCScalarRemapMin)) / (mat(IGCScalarRemapMax) - mat(IGCScalarRemapMin)));
        float remap2 = saturate((scalar2 - mat(IGCScalarRemapMin2)) / (mat(IGCScalarRemapMax2) - mat(IGCScalarRemapMin2)));
        float remap3 = saturate((scalar3 - mat(IGCScalarRemapMin3)) / (mat(IGCScalarRemapMax3) - mat(IGCScalarRemapMin3)));
        float cover1 = mat(IGCScalarUseMap) > 0.5 ? remap1 * step1 : step1;
        float bloodMix = max(max(remap1, remap2 * step2), remap3 * step3);
        float cover = max(max(cover1, step2), step3);

        // Normal: the base map, then each detail set's map laid over it.
        float4 uvB = i.texcoord14(), uvC = i.texcoord15();
        D4DetailSets sets = D4DetailSets(i.texcoord16().xy, uvB.zw, uvC.xy, uvC.zw);
        float3 n = sets.laid(d4UnpackNormal(d4Sample(normal, uvB.xy).xy));

        // The scalar layers' normals, each over the last, then over the detail.
        float3 layer1 = igcUnpack(d4SampleWith(tex52, uvNoiseSampler, uv1));
        float3 layer2 = igcUnpack(d4SampleWith(tex49, uvNoiseSampler, uv2));
        float3 layer3 = igcUnpack(d4SampleWith(tex214, uvNoiseSampler, uv3));
        float weight1 = cover1 * mat(IGCNormalIntensity), weight2 = mat(IGCNormalIntensity2) * step2,
              weight3 = mat(IGCNormalIntensity3) * step3;
        float3 over12 = float3((weight1 * layer2.z) * layer1.x + (layer2.x * weight2) * layer1.z,
                               (weight1 * layer2.z) * layer1.y + (layer2.y * weight2) * layer1.z, layer1.z * layer2.z);
        float invLen12 = rsqrt(dot(over12, over12));
        float overZ12 = invLen12 * over12.z;
        float3 over123 = float3((layer3.z * over12.x) * invLen12 + (layer3.x * weight3) * overZ12,
                                (layer3.z * over12.y) * invLen12 + (layer3.y * weight3) * overZ12, overZ12 * layer3.z);
        float invLen123 = rsqrt(dot(over123, over123));
        float overZ123 = invLen123 * over123.z;
        float3 layered = float3(n.x * overZ123 + (n.z * over123.x) * invLen123,
                                n.y * overZ123 + (n.z * over123.y) * invLen123, overZ123 * n.z);
        float3 nFinal = layered * rsqrt(dot(layered, layered));

        float3x3 tbn = i.tangentFrame();
        float3 nv = mul(nFinal, tbn);
        float3 vd = normalize(-p);
        float3 v = normalize(vd);

        float flash = d4HitFlashFresnel(nv, g, vd);
        D4ActorHitFlash hit = D4ActorHitFlash(flash, p);

        float4 albedoMap = d4Sample(albedo, i.texcoord12().zw);
        float3 color = lerp(albedoMap.xyz, mat(IGCBloodColor1).xyz * bloodMix, cover);
        float metalness = d4Sample(metal, i.texcoord12().xy).x;
        color = hit.over(color);
        float wet = d4ActorWetness();
        color = d4VertexColorTinted(color, i) * d4WetDarkenMonster(metalness, wet);

        float roughDetail = sets.roughness(d4Sample(roughness, uv0.xy).x);
        float death = d4DeathDarken(mat(DeathDarkenDuration), d4Bloodiness());
        float3 highlight = d4ActorHighlight(dot(v, normalize(g)));
        float2 uvEm = mat(ZSwitchUVsetsEmissive) == 1.0 ? uv0.zw : uv0.xy;

        D4ActorSurface s;
        s.albedo = d4DarkenAndHighlight(color, death, highlight);
        s.roughness = lerp(roughDetail, mat(FluidRoughness), cover) * d4WetRoughnessMonster(metalness, wet);
        s.metal = d4BoostedMetal(metalness);
        s.ao = d4Sample(ao, i.texcoord13().xy).x;
        s.viewNormal = nv;
        s.emission = (mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                          d4Sample(tex86, uvEm).x + hit.emission()) /
                      d4Exposure(tex151, exposureSampler)) *
                     mat(EmissiveMultiplier);
        s.visible = d4FadeKept(i);
        s.alpha = d4Sample(tex108, i.texcoord17().zw).x;
        specular = min(max(mat(IGCSpecularIntensity) * cover, 0.5), mat(IGCSpecularIntensity));
        return s;
    }
};
