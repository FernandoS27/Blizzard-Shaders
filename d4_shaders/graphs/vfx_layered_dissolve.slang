// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `vfx_actor_unique_gBuffer_layeredDissolve_lit_pbr` and the town portal
// (`vfx_actor_unique_townPortal_scrollOfTownPortal`): a colour map eaten by a
// masked dissolve through three bands of colour, the inner one glowing (as the
// monsters' `_layeredDissolve`, MonsterOpacityLayered), on graphs/vfx_actor.slang's
// recolour and glow.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

/// The dissolve map's UV by Dissolve UV Method: TEXCOORD13.xy (0), TEXCOORD9.zw (2),
/// else the bounds' angle and height (the object position in TEXCOORD7).
float2 vfxLayeredDissolveUv(Interpolants i)
{
    float4 objectPos = i.texcoord7();
    float method = mat(DissolveUVMethod);
    return method == LayerUv.First ? i.texcoord13().xy
         : method == LayerUv.Second ? i.texcoord9().zw
         : actor::boundsCylinderUv(objectPos);
}

/// The maps: the noise mask (97) in TEXCOORD10.zw, the colour in 12.zw, the
/// emissive mask in 11.zw, the vertex fresnel's emissive in 14.x; the normal,
/// roughness, metal and AO in 9.xy to 12.xy. The vertex's alpha (TEXCOORD3.x)
/// drives the dissolve. @p kPortal: the glow, by the emissive mask, lays the
/// emissive colour over the colour.
public struct VfxLayeredDissolve<let kPortal : bool> : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float d = saturate(((i.texcoord3().x * 2.0) * mat(AlphaDissolve) - 1.0) +
                           sampleMap(tex94, vfxLayeredDissolveUv(i)).x * sampleMap(tex97, i.texcoord10().zw).x);
        float inner = (mat(DissolveLayer1Thickness) + mat(DissolveLayer2Thickness)) + d;
        float first = asSwitch(d + mat(DissolveLayer1Thickness));
        float second = asSwitch(inner);
        float skin = asSwitch(inner + mat(DissolveLayer3Thickness));

        float glow = vfxGlow(sampleMap(tex86, i.texcoord11().zw).x * actor::vfxValues().x, i.texcoord14().x) +
                     mat(DissolveEmissiveIntensity) * (1.0 - second);
        float glowExposed = mat(EmissiveMultiplier) * glow;
        float emission = (mat(ExposureCompensationEnabled) > 0.5 ? glowExposed / readExposure(tex151, exposureSampler) :
                          glowExposed) *
                         mat(RemotePlayerAlphaFadeValue);

        float4 base = sampleMapWith(tex11, vfxNoiseSampler, i.texcoord12().zw);
        float3 band = lerp(lerp(mat(DissolveLayer1Color).xyz, mat(DissolveLayer2Color).xyz, first),
                           mat(DissolveLayer3Color).xyz, second);
        float3 color = lerp(band, base.xyz, skin);
        if (kPortal)
            color = lerp(color, mat(EmissiveColor).xyz, saturate(sampleMap(tex86, i.texcoord11().zw).x * emission));
        color = mat(UseVertexColor) > 0.5 ? color * i.color0().xyz : color;
        float3 recolored = vfxRecolor<VfxActorSkinned>(color * mat(ColorGlobalTint).xyz);

        float alpha = saturate(((asSwitch(d) * base.w) * mat(DruidHumanFormAlpha)) * mat(AlphaBrightnessGlobal)) *
                      i.color1().x;
        float threshold = ditherThreshold(i.position().xy);

        Surface s;
        s.albedo = vfxHostileTint(recolored);
        s.roughness = sampleMap(tex112, i.texcoord10().xy).x;
        s.metal = sampleMap(tex116, i.texcoord11().xy).x;
        s.ao = sampleMap(tex120, i.texcoord12().xy).x;
        s.normal = unpackNormal(sampleMap(tex47, i.texcoord9().xy).xy);
        s.emission = emission;
        s.coverage = 1.0;
        s.alpha = ((alpha < mat(AlphaTestThreshold) ? 0.0 : 1.0) * alpha) *
                  (mat(RemotePlayerAlphaFadeValue) >= threshold ? 1.0 : 0.0);
        return s;
    }
};
