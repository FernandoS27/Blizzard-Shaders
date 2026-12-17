// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `procgen_lava_monster_opaque_pbr`: three layers of lava (normal, roughness, colour and
// glow) blended by the vertex colour: one wrapped around the bounds as a cylinder, one
// on the first UV set bent by a distortion map, and a third the vertex colour's red
// lays over both. "Is Ashen" greys it into dull, metallic ash that does not glow.
// No frost, no blood.

#include "prelude.slangh"

/// The cylinder's tiling, the ash's shade (scale and floor), its saturation at most and the
/// ash's AO gain.
static const float kLavaCylinderTiling = 3.0;
static const float kLavaAshShade = 0.35;
static const float kLavaAshFloor = 0.05;
static const float kLavaAshSaturation = 0.1;
static const float kLavaAshAo = 3.0;

/// The cylinder's maps: read with the folded angle's derivatives, so its seam has none.
float4 lavaCylinderSample(Texture2D<float4> map, float2 uv, float2 grad)
{
    return map.SampleGrad(d4Sampler0, uv, ddxCoarse(grad), ddyCoarse(grad));
}

float3 lavaNormal(float2 xy)
{
    float2 n = toSigned(xy);
    return float3(n, normalZ(n));
}

struct ProcgenLavaMonsterUvs
{
    float ashAo;
    [ForceInline] __init(Interpolants i) { ashAo = i.texcoord15().y; }
};

public struct ProcgenLavaMonster : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        ProcgenLavaMonsterUvs uv = ProcgenLavaMonsterUvs(i);
        actor::Pixel px = actor::Pixel(i);
        float4 tangent = i.viewTangent();
        float4 objectPos = px.objectPos, c0 = i.color0();

        // The distortion, on the material's choice of UV.
        float uvType = mat(ChrGlobalUVType);
        float2 uvGlobal = uvType == LayerUv.First ? px.uv0.xy : uvType == LayerUv.Second ? px.uv0.zw :
                          uvType == LayerUv.BoundsCylinder ? actor::boundsCylinderUv(objectPos) : px.uv0.xy;
        float2 bend = toSigned(sampleMapWith(actor::distortionMap, uvNoiseSampler, matTexTransform(4, uvGlobal)).xy);
        float strength = mat(UVDistortionGlobalStrength) * mat(UVDistortionGlobalStrength);
        float2 uvBent = heroVfxMove(0, px.uv0.xy,
                                    float2(strength * (mat(UVDistortion1UStrength) * bend.x), strength *
                                           (mat(UVDistortion1VStrength) * bend.y)));
        float2 uvOver = matTexTransform(16, px.uv0.xy);

        // The cylinder on the projection direction's axes, turned inside out if asked.
        float3 axes = liquidAxes(objectPos.xyz);
        float2 cyl = liquidCylinderUv(matOn(InvertCylindricalUVs) ? -axes : axes, liquidAxes(actor::boundsMin().xyz),
                                      liquidAxes(actor::boundsMax().xyz));
        float folded = seamlessTurns(cyl.x);
        float2 grad = float2(folded, cyl.y);
        float2 uvCyl = cyl * kLavaCylinderTiling;

        float3 n =
            lerp(lerp(lavaNormal(sampleMap(actor::lavaNormalMap, uvBent).xy),
                      lavaNormal(lavaCylinderSample(actor::lavaNormalMap, uvCyl, grad).xy), c0.w),
                        lavaNormal(sampleMap(actor::lavaOverlayNormalMap, uvOver).xy), c0.x);
        float3 bitangent = cross(px.geomNormal, tangent.xyz) * tangent.w;
        float3 viewNormal = mul(n, float3x3(tangent.xyz, bitangent, px.geomNormal));

        actor::HitFlash hit = px.hit(viewNormal);

        float rough =
            lerp(lerp(sampleMap(actor::lavaRoughnessMap, uvBent).x,
                      lavaCylinderSample(actor::lavaRoughnessMap, uvCyl, grad).x, c0.w),
                           sampleMap(actor::lavaOverlayRoughnessMap, uvOver).x, c0.x);
        float3 base =
            lerp(lerp(sampleMap(actor::lavaAlbedoMap, uvBent).xyz,
                      lavaCylinderSample(actor::lavaAlbedoMap, uvCyl, grad).xyz, c0.w),
                           sampleMap(actor::lavaOverlayColorMap, uvOver).xyz, c0.x);
        float glowMap = lerp(sampleMap(actor::lavaEmissiveMap, uvBent).x,
                             lavaCylinderSample(actor::lavaEmissiveMap, uvCyl, grad).x, c0.w);
        float lava = lerp(mat(EmissiveMultiplier) * glowMap, sampleMap(actor::lavaOverlayEmissiveMap, uvOver).x, c0.x);

        // Ash: the colour's hue kept, nearly grey, as bright as the bumps' rough tops.
        bool ashen = matOn(IsAshen);
        float3 hsv = rgbToHsv(base);
        float ash = (n.y * kLavaAshShade) * rough + kLavaAshFloor;
        float3 color = ashen ? hsvToRgb(float3(hsv.x, min(hsv.y, kLavaAshSaturation), ash)) : base;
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
        actor::Rim rim = actor::Rim(actor::rimGlow(normalize(viewNormal), actor::boundsHeight(objectPos)));

        actor::Surface s;
        s.albedo = rim.over(actor::darkenAndHighlight(color, death, highlight));
        s.roughness = (ashen ? hsv.z + 0.5 : mat(RoughnessMultiplier) * rough) * wet.smoothing(metalness);
        s.metal = boostedMetal(metalness);
        s.ao = mat(AOMultiplier) * (ashen ? uv.ashAo * kLavaAshAo : 1.0);
        s.viewNormal = viewNormal;
        s.emission = actor::emitted(highlight, (ashen ? 0.0 : lava) + hit.emission()) + rim.glow;
        s.visible = true;
        s.alpha = 1.0;
        return s;
    }
};
