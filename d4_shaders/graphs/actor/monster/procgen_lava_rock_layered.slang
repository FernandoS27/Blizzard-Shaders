// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `procgen_lava_monster_opaque_pbr_rock_layeredDissolve` (layer 22): procgen_lava_rock.slang's
// rock, its maps four CBMatTex rows on (the first two layers' on 16, the third's on 12, the
// distortion's on 8), the third map's blue its occlusion (the raw vertex green once ashen),
// eaten through three bands of colour as MonsterOpacityLayered eats the skin. The root is
// roots/blend/actor_blend_ps.slang, faded by the depth gap (ActorBlendSoftFade).

#include "prelude.slangh"
__include "graphs/actor/monster/procgen_lava_rock";
__include "graphs/actor/monster/skin";

/// Where the layered rock's vertex program leaves its sets: the dissolve's second set and its
/// noise in TEXCOORD12, its first set in 14's zw, the raw vertex colour in 15; the layers'
/// maps on the first UV set through CBMatTex rows 16 and 12.
struct ProcgenLavaRockLayeredUvs
{
    float2 near, far;
    MonsterUvs dissolve;
    float4 paint;

    [ForceInline] __init(Interpolants i, actor::Pixel px)
    {
        near = matTexTransform(16, px.uv0.xy);
        far = matTexTransform(12, px.uv0.xy);
        dissolve = (MonsterUvs)0;
        dissolve.dissolveNoise = i.texcoord12().zw;
        float method = mat(DissolveUVMethod);
        dissolve.dissolveSwipe = method == LayerUv.First ? i.texcoord14().zw
                               : method == LayerUv.Second ? i.texcoord12().xy
                               : actor::boundsCylinderUv(px.objectPos);
        paint = i.texcoord15();
    }
};

public struct ProcgenLavaRockLayered : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        actor::Pixel px = actor::Pixel(i);
        ProcgenLavaRockLayeredUvs uv = ProcgenLavaRockLayeredUvs(i, px);
        float4 tangent = i.viewTangent();
        float4 c0 = i.color0();

        float3 surface = lerp(lerp(sampleMap(lavarock::surface1Map, uv.near).xyz,
                                   sampleMap(lavarock::surface2Map, uv.near).xyz, c0.z),
                              sampleMap(lavarock::surface3Map, uv.far).xyz, c0.x);
        float3 n = lerp(lerp(lavarock::normalOf(sampleMap(lavarock::normal1Map, uv.near)),
                             lavarock::normalOf(sampleMap(lavarock::normal2Map, uv.near)), c0.z),
                        lavarock::normalOf(sampleMap(lavarock::normal3Map, uv.far)), c0.x);
        float3 bitangent = cross(px.geomNormal, tangent.xyz) * tangent.w;
        float3 viewNormal = mul(n, float3x3(tangent.xyz, bitangent, px.geomNormal));

        actor::HitFlash hit = px.hit(viewNormal);

        float3 lava = lerp(lerp(sampleMap(lavarock::lava1Map, uv.near).xyz,
                                sampleMap(lavarock::lava2Map, uv.far).xyz, c0.z),
                           sampleMap(lavarock::lava3Map, uv.far).xyz, c0.x);
        float3 albedo = lerp(lerp(sampleMap(lavarock::color1Map, uv.near).xyz,
                                  sampleMap(lavarock::color2Map, uv.near).xyz, c0.z),
                             sampleMap(lavarock::color3Map, uv.far).xyz, c0.x);
        float3 base = lerp(albedo, lava, lava.x);

        // The glow's noise, on the first UV set bent by the distortion on the material's choice.
        float uvType = mat(ChrGlobalUVType);
        float2 uvGlobal = uvType == LayerUv.First ? px.uv0.xy : uvType == LayerUv.Second ? px.uv0.zw :
                          uvType == LayerUv.BoundsCylinder ? actor::boundsCylinderUv(px.objectPos) : px.uv0.xy;
        float2 bend = toSigned(sampleMapWith(actor::distortionMap, uvNoiseSampler, matTexTransform(8, uvGlobal)).xy);
        float strength = mat(UVDistortionGlobalStrength) * mat(UVDistortionGlobalStrength);
        float2 uvNoise = heroVfxMove(4, px.uv0.xy,
                                     float2(strength * (mat(UVDistortion1UStrength) * bend.x), strength *
                                            (mat(UVDistortion1VStrength) * bend.y)));
        float noise = sampleMap(actor::noiseMap, uvNoise).x * lavarock::kNoiseRange + lavarock::kNoiseFloor;
        float glow = mat(EmissiveAdd) + (noise * lava.x) * mat(EmissiveMultiplier);

        // Ash: the colour's hue kept, nearly grey, at its value's shade.
        bool ashen = matOn(IsAshen);
        float3 hsv = rgbToHsv(base);
        float ash = pow(hsv.z, lavarock::kAshGamma) * lavarock::kAshShade + lavarock::kAshFloor;
        float3 color = ashen ? hsvToRgb(float3(hsv.x, min(hsv.y, lavarock::kAshSaturation), ash)) : base;
        float metalness = ashen ? ash : 0.0;
        color = MonsterOpacityLayered.color(color, uv.dissolve);

        float3 tinted = color * saturate((actor::hitFlashTint() - 1.0) * hit.tintWeight + 1.0);
        color = hit.proximity * ((tinted - color) + (hit.color - tinted) * saturate(hit.boosted)) + color;
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        float wetDarken = wet.darkening(metalness);
        if (matOn(UseVertexColor))
            color = color * (mat(VertexColorInfluence) * (c0.xyz - 1.0) + 1.0);
        color = color * wetDarken;
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::bloodiness());
        float3 highlight = actor::highlight(dot(px.viewVec, normalize(px.geomNormal)));
        actor::Rim rim = actor::Rim(actor::rimGlow(normalize(viewNormal), actor::boundsHeight(px.objectPos)));

        actor::Surface s;
        s.albedo = rim.over(actor::darkenAndHighlight(color, death, highlight));
        s.roughness = (ashen ? surface.x * 0.5 + 0.5 : surface.y) * wet.smoothing(metalness);
        s.metal = boostedMetal(metalness);
        s.ao = mat(AOMultiplier) * (ashen ? uv.paint.y : surface.z);
        s.viewNormal = viewNormal;
        s.emission = actor::emitted(highlight, MonsterOpacityLayered.emission(hit.emission(), uv.dissolve) +
                                                   (ashen ? 0.0 : glow)) +
                     rim.glow;
        s.visible = true;
        s.alpha = MonsterOpacityLayered.alpha(1.0, uv.dissolve, i);
        return s;
    }
};
