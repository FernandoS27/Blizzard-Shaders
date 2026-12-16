// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The monsters' effect overlay (`monster_opaque_effectOverlay` and its alpha test): a
// second surface (normal, colour, emissive and roughness) laid over the monster where
// a distorted noise and a mask say; no blood and no frost.

implementing d4_shaders;

#define mat(name) D4_MAT_##name
// The CBMatTex rows of the emissive colour map's and the distortion's transforms.
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif
#ifndef D4_MATTEX_OVERLAY_DISTORTION
#define D4_MATTEX_OVERLAY_DISTORTION 0
#endif

// The overlay's roughness (115).
#ifdef D4_VK_BINDINGS
#define D4_OVERLAY_ROLE(id) \
    [[vk::binding(D4_VK_T_tex##id, 1)]] Texture2D<float4> tex##id : register(D4_T_tex##id);
#else
#define D4_OVERLAY_ROLE(id) \
    Texture2D<float4> tex##id : register(D4_T_tex##id);
#endif
#ifndef D4_T_tex115
#define D4_T_tex115 t0
#endif
D4_OVERLAY_ROLE(115)

/// The overlay's maps on TEXCOORD15's xy and on a noise UV of the material's choice,
/// its colour (tex43, tex45), normal (tex52), emissive (tex99) and roughness (tex115)
/// averaged or summed over the two; its mask the noise (tex97, distorted by tex105)
/// times tex93.
public struct MonsterEffectOverlay : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float2 uvO = i.texcoord15().xy;

        // The overlay's UVs: the distortion map's and the noise's, by the noise UV type.
        float type = mat(ChrNoiseUVType);
        float2 uvD = type == 0.0 ? uv0.xy
                   : type == 2.0 ? uv0.zw
                   : type == 1.0 ? float2(d4BoundsAngle(obj), 1.0 - d4BoundsAt(obj, 2))
                                 : uv0.xy;
        float2 d = d4SampleWith(tex105, uvNoiseSampler, d4MatTexTransform(D4_MATTEX_OVERLAY_DISTORTION, uvD)).xy * 2.0 - 1.0;
        float2 lean = float2((mat(UVDistortion1UStrength) * d.x) * mat(UVDistortionGlobalStrength),
                             (mat(UVDistortion1VStrength) * d.y) * mat(UVDistortionGlobalStrength));
        float2 uvN = type == 0.0 ? i.texcoord16().zw
                   : type == 2.0 ? i.texcoord17().xy
                   : type == 1.0 ? heroCylinderUv(obj.xyz)
                                 : float2(0.0, 0.0);
        float overlay = ((d4SampleWith(tex97, uvNoiseSampler, uvN + lean).x * mat(NoiseMultiplyContrastFactor)) *
                         d4SampleWith(tex97, uvNoiseSampler, lean + uvO).x) *
                        d4Sample(tex93, i.texcoord16().xy).x;

        // Normal: the overlay's two reads combined, over the base map by the mask.
        float2 n1 = d4Sample(tex52, uvO).xy * 2.0 - 1.0;
        float z1 = d4NormalZ(n1);
        float2 n2 = d4Sample(tex52, uvN).xy * 2.0 - 1.0;
        float z2 = d4NormalZ(n2);
        float3 o = normalize(float3(n2.x * z1 + z2 * n1.x, n2.y * z1 + z2 * n1.y, z2 * z1));
        float2 nb = d4Sample(normal, i.texcoord13().zw).xy * 2.0 - 1.0;
        float zb = d4NormalZ(nb);
        float3 c = float3(nb.x * o.z + o.x * zb, nb.y * o.z + o.y * zb, zb * o.z);
        float3 n = lerp(float3(nb, zb), normalize(c), overlay);
        float3x3 tbn = i.tangentFrame();
        float3 nv = mul(n, tbn);

        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float gDotV = dot(v, normalize(g));

        float flash = d4HitFlashFresnel(nv, g, vd);
        float glow = d4ActorRimGlow(normalize(nv), d4BoundsHeight(obj));
        D4ActorHitFlash hit = D4ActorHitFlash(flash, p);
        float4 over = d4ActorOverrideColor();

        // Emission: the mask, the overlay's two reads over it, the fresnel-weighted map and the colour.
        float2 uvEm = mat(ZSwitchUVsetsEmissive) == 1.0 ? uv0.zw : uv0.xy;
        float mask = lerp(d4Sample(tex86, uvEm).x, d4Sample(tex99, uvO).x + d4Sample(tex99, uvN).x, overlay);
        float emMap = d4ActorEmissiveMap(i.texcoord14().zw, gDotV);
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = d4ActorEmissiveColor(obj, i.texcoord15().zw, D4_MATTEX_EMISSIVE);

        float3 overlayColor = (d4Sample(tex43, uvO).xyz * mat(ColorNoiseMultiplier)) * d4Sample(tex45, uvN).xyz;
        float3 color = lerp(lerp(d4Sample(albedo, i.texcoord13().xy).xyz, overlayColor, overlay), emColor, emLerp);
        color = lerp(color, over.xyz, over.w * glow);
        float metalness = lerp(d4Sample(metal, i.texcoord12().xy).x, mat(Metalness), overlay);
        float wet = d4ActorWetness();
        color = hit.over(color);
        color = d4VertexColorTinted(color, i);
        color = color * ((saturate(1.0 - metalness * 0.300000012) * -0.649999976) * wet + 1.0);
        float death = d4DeathDarken(mat(DeathDarkenDuration), d4Bloodiness());
        float3 highlight = d4ActorHighlight(gDotV);
        float rough = lerp(d4Sample(roughness, uv0.xy).x, (d4Sample(tex115, uvO).x + d4Sample(tex115, uvN).x) * 0.5, overlay);

        D4ActorSurface s;
        s.albedo = d4DarkenAndHighlight(color, death, highlight);
        // 0.036 as the graph folds it (0.3 * 0.12), not the nearest float.
        s.roughness = rough * (wet * (metalness * asfloat(0x3D1374BBu) - 0.120000005) + 1.0);
        s.metal = d4BoostedMetal(metalness);
        s.ao = mat(AOMultiplier) * d4Sample(ao, i.texcoord12().zw).x;
        s.viewNormal = nv;
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (hit.emission() + glow) +
                             (mat(EmissiveTextureMultiplier) * (emMap + mask)) * mat(EmissiveMultiplier)) /
                     d4Exposure(tex151, exposureSampler);
        s.visible = d4FadeKept(i);
        s.alpha = d4Sample(albedo, i.texcoord13().xy).w;
        return s;
    }
};
