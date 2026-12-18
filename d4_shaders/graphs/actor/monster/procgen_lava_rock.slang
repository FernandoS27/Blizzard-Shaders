// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `procgen_lava_monster_opaque_pbr_rock` (layer 22): rock over lava in three layers of
// colour, normal, roughness and lava, the vertex colour's blue picking the first or the
// second (on CBMatTex rows 12, the second's lava on 8) and its red laying the third (8) over
// them. The lava colours the rock by its own red and glows through a noise the distortion
// map bends. "Is Ashen" greys it as procgen_lava.slang does, from the value alone. The tail
// (hit flash, wetness, death, highlight, rim) is ProcgenLavaMonster's; the root is
// roots/blend/actor_blend_ps.slang, faded by the depth gap (ActorBlendSoftFade).

#include "prelude.slangh"

namespace diablo4::lavarock
{
/// The three layers' colour, normal, surface (x: the ash's roughness, y: the roughness) and
/// lava (the colour it lays, by its red, and the glow) maps [inferred].
public property Texture2D<float4> color1Map { get { return tex13; } }
public property Texture2D<float4> color2Map { get { return tex15; } }
public property Texture2D<float4> color3Map { get { return tex11; } }
public property Texture2D<float4> normal1Map { get { return tex48; } }
public property Texture2D<float4> normal2Map { get { return tex49; } }
public property Texture2D<float4> normal3Map { get { return tex47; } }
public property Texture2D<float4> surface1Map { get { return tex113; } }
public property Texture2D<float4> surface2Map { get { return tex112; } }
public property Texture2D<float4> surface3Map { get { return tex114; } }
public property Texture2D<float4> lava1Map { get { return tex202; } }
public property Texture2D<float4> lava2Map { get { return tex203; } }
public property Texture2D<float4> lava3Map { get { return tex201; } }

/// The glow noise's floor and range.
public static const float kNoiseFloor = 0.05;
public static const float kNoiseRange = 0.95;
/// The ash: its value's gamma, shade and floor, and its saturation at most.
public static const float kAshGamma = 0.6;
public static const float kAshShade = 0.59000003;
public static const float kAshFloor = 0.01;
public static const float kAshSaturation = 0.15;

/// A layer's tangent-space normal from its map's two channels.
public float3 normalOf(float4 map)
{
    float2 n = toSigned(map.xy);
    return float3(n, normalZ(n));
}
} // namespace diablo4::lavarock

/// The rock's UVs: the first two layers' and the third's, through CBMatTex rows 12 and 8.
struct ProcgenLavaRockUvs
{
    float2 near, far;
    [ForceInline] __init(float2 uv0)
    {
        near = matTexTransform(12, uv0);
        far = matTexTransform(8, uv0);
    }
};

public struct ProcgenLavaRock : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        actor::Pixel px = actor::Pixel(i);
        ProcgenLavaRockUvs uv = ProcgenLavaRockUvs(px.uv0.xy);
        float4 tangent = i.viewTangent();
        float4 c0 = i.color0();

        float2 surface = lerp(lerp(sampleMap(lavarock::surface1Map, uv.near).xy,
                                   sampleMap(lavarock::surface2Map, uv.near).xy, c0.z),
                              sampleMap(lavarock::surface3Map, uv.far).xy, c0.x);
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
        float2 bend = toSigned(sampleMapWith(actor::distortionMap, uvNoiseSampler, matTexTransform(0, uvGlobal)).xy);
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
        s.ao = 1.0;
        s.viewNormal = viewNormal;
        s.emission = actor::emitted(highlight, (ashen ? 0.0 : glow) + hit.emission()) + rim.glow;
        s.visible = true;
        s.alpha = 1.0;
        return s;
    }
};
