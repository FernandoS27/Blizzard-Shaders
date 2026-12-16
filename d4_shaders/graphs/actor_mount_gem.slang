// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The mounts' flowing gems (`mount_opaque_flowGem`, its alpha test and dithered blur):
// the item's gem over the mount's surface without detail sets.

implementing d4_shaders;

#define mat(name) D4_MAT_##name
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// Metal and albedo in TEXCOORD12, AO and the normal in 13, the noises' UVs in 14, the dye
/// mask and the distortion in 15, the emissive map and translucency in 16, the emissive
/// colour and the gem mask in 17.
public struct MountFlowGem<O : IMountOpacity> : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 t = i.viewTangent();
        float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float vertexMask = i.texcoord11().z;
        float2 bounds = float2(d4BoundsAngle(obj), 1.0 - d4BoundsAt(obj, 2));
        bool uvSets = mat(FlowGemUVMethod) == 1.0;

        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float gDotV = dot(v, normalize(g));
        float alphaNoise = flowGemNoise(uvSets ? i.texcoord15().zw : bounds, uvSets ? i.texcoord14().xy : bounds,
                                        uvSets ? i.texcoord14().zw : bounds, p, g, t, gDotV);

        // The base normal alone (the frost below folds its unpacking's offset).
        float2 nb2 = d4Sample(normal, i.texcoord13().zw).xy * 2.0;
        float2 nb = nb2 - 1.0;
        float zb = d4NormalZ(nb);
        float3x3 tbn = i.tangentFrame();
        float3 nv = mul(float3(nb, zb), tbn);
        float fresnel = d4ActorFresnel(dot(v, normalize(nv)), mat(FresnelDoubleSided), mat(FresnelPower), mat(FresnelSlope));

        float3 grad = flowGemGradient(alphaNoise, obj);
        float4 albedoMap = d4Sample(albedo, i.texcoord12().zw);
        float gemMask = d4Sample(tex93, i.texcoord17().zw).x;
        float3 base = flowGemBase(albedoMap.xyz, gemMask, grad, d4Sample(tex203, i.texcoord16().zw).x, fresnel);

        float ao = d4Sample(ao, i.texcoord13().xy).x;
        float height = d4BoundsHeight(obj);

        // The dye: as the mount's, over the gem.
        float dyeMask = d4Sample(tex54, i.texcoord15().xy).x;
        D4Dye dye = D4Dye(uv0.xy, dyeMask, base, d4Sample(roughness, uv0.xy).x);
        float metalness = mat(UsesDyeOpacityPackedTexture) > 0.5 ? dye.tex.z : d4Sample(metal, i.texcoord12().xy).x;

        // Emission: the mask with the gradient added, the fresnel-weighted map and the colour.
        float mask = (mat(EmissiveAddMultiplier) * grad.x) * gemMask +
                     d4Sample(tex86, mat(ZSwitchUVsetsEmissive) == 1.0 ? uv0.zw : uv0.xy).x;
        float emMap = d4ActorEmissiveMap(i.texcoord16().xy, gDotV);
        float2 uvColor = mat(EmissiveColorTextureUV) == 1.0 ? bounds : i.texcoord17().xy;
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = mat(EmissiveColorSource) == 1.0 ? d4Sample(tex11, d4MatTexTransform(D4_MATTEX_EMISSIVE, uvColor)).xyz
                                                         : mat(EmissiveColor).xyz;

        // The override colour on the rim, before the vertex colour and the wetness.
        float glow = d4ActorRimGlow(normalize(nv), height);
        float4 over = d4ActorOverrideColor();
        float3 color = lerp(dye.over(base), emColor, emLerp);
        color = lerp(color, over.xyz, over.w * glow);
        float wet = d4ActorWetness();
        color = d4VertexColorTinted(color, i) * d4WetDarken(metalness, wet);

        // Frost: as the mount's, an ice tint and normal.
        float frost = d4ActorSurfaceState().y * d4FrostCover(vertexMask, ao, obj, uv0.xy);
        float3 nf = d4FrostNormalFromRaw(nb2, nb, zb, frost, obj);
        color = d4Frosted(color, frost);
        float3 highlight = d4ActorHighlight(gDotV);

        float death = d4DeathDarken(mat(DeathDarkenDuration), d4Bloodiness());

        D4ActorSurface s;
        s.albedo = d4DarkenAndHighlight(color, death, highlight);
        s.roughness = d4FrostedRoughness(dye.roughness * d4WetRoughness(metalness, wet), frost);
        s.metal = d4FrostedMetal(metalness, frost);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = mul(nf, tbn);
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier) + glow) /
                     d4Exposure(tex151, exposureSampler);
        s.visible = d4FadeKept(i);
        s.alpha = O.alpha(albedoMap.w, i);
        return s;
    }
};
