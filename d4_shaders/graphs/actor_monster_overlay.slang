// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The monsters' effect overlay (`monster_opaque_effectOverlay` and its alpha test): a
// second surface (normal, colour, emissive and roughness) laid over the monster where
// a distorted noise and a mask say; no blood and no frost.

implementing d4_shaders;
using namespace diablo4;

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
public struct MonsterEffectOverlay : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 objectPos = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float2 uvO = i.texcoord15().xy;

        // The overlay's UVs: the distortion map's and the noise's, by the noise UV type.
        float type = mat(ChrNoiseUVType);
        float2 uvD = type == LayerUv.First ? uv0.xy
                   : type == LayerUv.Second ? uv0.zw
                   : type == LayerUv.BoundsCylinder ? actor::boundsCylinderUv(objectPos)
                   : uv0.xy;
        float2 d = sampleMapWith(tex105, uvNoiseSampler, matTexTransform(D4_MATTEX_OVERLAY_DISTORTION, uvD)).xy * 2.0 - 1.0;
        float2 lean = float2((mat(UVDistortion1UStrength) * d.x) * mat(UVDistortionGlobalStrength),
                             (mat(UVDistortion1VStrength) * d.y) * mat(UVDistortionGlobalStrength));
        float2 uvN = type == LayerUv.First ? i.texcoord16().zw
                   : type == LayerUv.Second ? i.texcoord17().xy
                   : type == LayerUv.BoundsCylinder ? heroCylinderUv(objectPos.xyz)
                   : float2(0.0, 0.0);
        float overlay = ((sampleMapWith(tex97, uvNoiseSampler, uvN + lean).x * mat(NoiseMultiplyContrastFactor)) *
                         sampleMapWith(tex97, uvNoiseSampler, lean + uvO).x) *
                        sampleMap(tex93, i.texcoord16().xy).x;

        // Normal: the overlay's two reads combined, over the base map by the mask.
        float2 n1 = sampleMap(tex52, uvO).xy * 2.0 - 1.0;
        float z1 = normalZ(n1);
        float2 n2 = sampleMap(tex52, uvN).xy * 2.0 - 1.0;
        float z2 = normalZ(n2);
        float3 o = normalize(float3(n2.x * z1 + z2 * n1.x, n2.y * z1 + z2 * n1.y, z2 * z1));
        float2 baseXy = sampleMap(normal, i.texcoord13().zw).xy * 2.0 - 1.0;
        float baseZ = normalZ(baseXy);
        float3 c = float3(baseXy.x * o.z + o.x * baseZ, baseXy.y * o.z + o.y * baseZ, baseZ * o.z);
        float3 n = lerp(float3(baseXy, baseZ), normalize(c), overlay);
        float3x3 tbn = i.tangentFrame();
        float3 viewNormal = mul(n, tbn);

        float3 viewDir = normalize(-viewPos);
        float3 viewVec = normalize(viewDir);
        float gDotV = dot(viewVec, normalize(geomNormal));

        float flash = actor::hitFlashFresnel(viewNormal, geomNormal, viewDir);
        float glow = actor::rimGlow(normalize(viewNormal), actor::boundsHeight(objectPos));
        actor::HitFlash hit = actor::HitFlash(flash, viewPos);
        float4 over = actor::overrideColor();

        // Emission: the mask, the overlay's two reads over it, the fresnel-weighted map and the colour.
        float2 uvEm = mat(ZSwitchUVsetsEmissive) == UvSet.Second ? uv0.zw : uv0.xy;
        float mask = lerp(sampleMap(tex86, uvEm).x, sampleMap(tex99, uvO).x + sampleMap(tex99, uvN).x, overlay);
        float emMap = actor::emissiveMap(i.texcoord14().zw, gDotV);
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = actor::emissiveColor(objectPos, i.texcoord15().zw, D4_MATTEX_EMISSIVE);

        float3 overlayColor = (sampleMap(tex43, uvO).xyz * mat(ColorNoiseMultiplier)) * sampleMap(tex45, uvN).xyz;
        float3 color = lerp(lerp(sampleMap(albedo, i.texcoord13().xy).xyz, overlayColor, overlay), emColor, emLerp);
        color = lerp(color, over.xyz, over.w * glow);
        float metalness = lerp(sampleMap(metal, i.texcoord12().xy).x, mat(Metalness), overlay);
        float wet = actor::wetness();
        color = hit.over(color);
        color = actor::vertexColorTinted(color, i);
        color = color * ((saturate(1.0 - metalness * 0.300000012) * -0.649999976) * wet + 1.0);
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::bloodiness());
        float3 highlight = actor::highlight(gDotV);
        float rough = lerp(sampleMap(roughness, uv0.xy).x, (sampleMap(tex115, uvO).x + sampleMap(tex115, uvN).x) * 0.5, overlay);

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        // 0.036 as the graph folds it (0.3 * 0.12), not the nearest float.
        s.roughness = rough * (wet * (metalness * asfloat(0x3D1374BBu) - 0.120000005) + 1.0);
        s.metal = boostedMetal(metalness);
        s.ao = mat(AOMultiplier) * sampleMap(ao, i.texcoord12().zw).x;
        s.viewNormal = viewNormal;
        s.emission = mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (hit.emission() + glow) +
                             (mat(EmissiveTextureMultiplier) * (emMap + mask)) * mat(EmissiveMultiplier)) /
                     readExposure(tex151, exposureSampler);
        s.visible = fadeKept(i);
        s.alpha = sampleMap(albedo, i.texcoord13().xy).w;
        return s;
    }
};
