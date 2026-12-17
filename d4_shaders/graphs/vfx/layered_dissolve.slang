// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `vfx_actor_unique_gBuffer_layeredDissolve_lit_pbr` and the town portal
// (`vfx_actor_unique_townPortal_scrollOfTownPortal`): a colour map eaten by a
// masked dissolve through three bands of colour, the inner one glowing (as the
// monsters' `_layeredDissolve`, MonsterOpacityLayered), on graphs/vfx/actor.slang's
// recolour and glow.

#include "prelude.slangh"

/// VfxLayeredDissolve's interpolants: the object position, each map's UV (the dissolve's on
/// two sets), and the vertex fresnel's emissive.
struct LayeredDissolveUvs
{
    float4 objectPos;
    float2 dissolve, dissolveSecond, normal, roughness, noiseMask, metal, mask, ao, color;
    float fresnelGlow;
    [ForceInline] __init(Interpolants i)
    {
        objectPos = i.texcoord7();
        normal = i.texcoord9().xy;
        dissolveSecond = i.texcoord9().zw;
        roughness = i.texcoord10().xy;
        noiseMask = i.texcoord10().zw;
        metal = i.texcoord11().xy;
        mask = i.texcoord11().zw;
        ao = i.texcoord12().xy;
        color = i.texcoord12().zw;
        dissolve = i.texcoord13().xy;
        fresnelGlow = i.texcoord14().x;
    }
};

/// The dissolve map's UV by Dissolve UV Method: its first or second set, else the bounds'
/// angle and height.
float2 vfxLayeredDissolveUv(LayeredDissolveUvs uv)
{
    float method = mat(DissolveUVMethod);
    return method == LayerUv.First ? uv.dissolve
         : method == LayerUv.Second ? uv.dissolveSecond
         : actor::boundsCylinderUv(uv.objectPos);
}

/// The dissolve map, by a noise mask (97), against the vertex's dissolve value; the layers'
/// colours between. @p kPortal: the glow, by the emissive mask, lays the emissive colour
/// over the colour.
public struct VfxLayeredDissolve<let kPortal : bool> : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        LayeredDissolveUvs uv = LayeredDissolveUvs(i);
        float d = saturate(((VfxLayout.dissolveAmount(i) * 2.0) * mat(AlphaDissolve) - 1.0) +
                           sampleMap(vfx::dissolveMap, vfxLayeredDissolveUv(uv)).x * sampleMap(vfx::noiseMap1, uv.noiseMask).x);
        float inner = (mat(DissolveLayer1Thickness) + mat(DissolveLayer2Thickness)) + d;
        float first = asSwitch(d + mat(DissolveLayer1Thickness));
        float second = asSwitch(inner);
        float skin = asSwitch(inner + mat(DissolveLayer3Thickness));

        float glow = vfxGlow(sampleMap(emissiveMaskMap, uv.mask).x * actor::vfxValues().x, uv.fresnelGlow) +
                     mat(DissolveEmissiveIntensity) * (1.0 - second);
        float glowExposed = mat(EmissiveMultiplier) * glow;
        float emission = (matOn(ExposureCompensationEnabled) ? glowExposed / viewExposure() :
                          glowExposed) *
                         mat(RemotePlayerAlphaFadeValue);

        float4 base = sampleMapWith(vfx::colorMap, vfxNoiseSampler, uv.color);
        float3 band = lerp(lerp(mat(DissolveLayer1Color).xyz, mat(DissolveLayer2Color).xyz, first),
                           mat(DissolveLayer3Color).xyz, second);
        float3 color = lerp(band, base.xyz, skin);
        if (kPortal)
            color = lerp(color, mat(EmissiveColor).xyz, saturate(sampleMap(emissiveMaskMap, uv.mask).x * emission));
        color = matOn(UseVertexColor) ? color * i.color0().xyz : color;
        float3 recolored = vfxRecolor<VfxActorSkinned>(color * mat(ColorGlobalTint).xyz);

        float alpha = saturate(((asSwitch(d) * base.w) * mat(DruidHumanFormAlpha)) * mat(AlphaBrightnessGlobal)) *
                      i.color1().x;
        float threshold = ditherThreshold(i.position().xy);

        Surface s;
        s.albedo = vfxHostileTint(recolored);
        s.roughness = sampleMap(vfx::roughnessMap, uv.roughness).x;
        s.metal = sampleMap(vfx::metalMap, uv.metal).x;
        s.ao = sampleMap(vfx::aoMap, uv.ao).x;
        s.normal = unpackNormal(sampleMap(vfx::normalMap, uv.normal).xy);
        s.emission = emission;
        s.coverage = 1.0;
        s.alpha = ((alpha < mat(AlphaTestThreshold) ? 0.0 : 1.0) * alpha) *
                  (mat(RemotePlayerAlphaFadeValue) >= threshold ? 1.0 : 0.0);
        return s;
    }
};
