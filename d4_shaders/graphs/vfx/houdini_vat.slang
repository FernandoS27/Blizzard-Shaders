// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `vfx_houdiniVAT_gBuffer_gradient_lit` (P31): the simulation's colours, opaque, with a
// third colour lerped in by a gradient the VAT's colour texture (11) holds at this frame.

#include "prelude.slangh"

/// Where the vertex sits in the VAT: its column (x) and its row's offset (y).
struct HoudiniVatUvs
{
    float2 vat;
    [ForceInline] __init(Interpolants i) { vat = i.texcoord7().xy; }
};

public struct VfxHoudiniVatGradient : IViewGraph
{
    public static Surface evaluate(Interpolants i)
    {
        HoudiniVatUvs uv = HoudiniVatUvs(i);
        // The frame's row, as the vertex program steps it (graphs/vertex/wind_noise.slang); the game
        // reads it through the exposure's sampler.
        float row = floor(appearance::animFrames() * appearance::animTime()) / (appearance::animFrames() + kFloatEpsilon) + uv.vat.y;
        float z = vfx::vatColorMap.SampleLevel(exposureSampler, float2(uv.vat.x, row), 0.0).z;
        float span = mat(VertAnimScale) - mat(VertAnimMin);
        float g = saturate((saturate(saturate((z * span) / span) + mat(GradientOffset)) - 0.5) * mat(GradientContrast) + 0.5);

        float4 vertexFresnel = i.texcoord(D4_VFX_FRESNEL);
        float scale = matOn(FresnelToggle) ? vertexFresnel.x : 1.0;
        float3 color = (mat(Color2).xyz - mat(Color).xyz) * scale + mat(Color).xyz;
        color = (color - mat(Color3).xyz) * g + mat(Color3).xyz;
        color = matOn(UseVertexColor) ? color * i.color0().xyz : color;
        float3 recolored = vfxRecolor<VfxActorSkinned>(color * mat(ColorGlobalTint).xyz);
        float glow = vfxGlow(mat(Emissive) * actor::vfxValues().x, vertexFresnel.y);

        float glowExposed = glow * mat(EmissiveMultiplier);
        float emission = matOn(ExposureCompensationEnabled) ? glowExposed / viewExposure() :
                         glowExposed;

        Surface s;
        s.albedo = vfxHostileTint(recolored);
        s.roughness = mat(Roughness);
        s.metal = gbuffer::encodeMetal(mat(Metalness));
        s.ao = 1.0;
        s.normal = i.viewNormal();
        s.emission = emission * mat(RemotePlayerAlphaFadeValue);
        s.coverage = 1.0;
        s.alpha = 1.0;
        return s;
    }
};
