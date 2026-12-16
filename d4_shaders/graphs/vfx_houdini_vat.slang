// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `vfx_houdiniVAT_gBuffer_gradient_lit` (P31): the simulation's colours, opaque, with a
// third colour lerped in by a gradient the VAT's colour texture (11) holds at this frame.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

#ifndef D4_VFX_FRESNEL
#define D4_VFX_FRESNEL 14
#endif

public struct VfxHoudiniVatGradient : IViewGraph
{
    public static Surface evaluate(Interpolants i)
    {
        // The frame's row, as the vertex program steps it (noise_vanim.slang); the game
        // reads it through the exposure's sampler.
        float row = floor(gAppearance[6].w * gAppearance[6].x) / (gAppearance[6].w + kFloatEpsilon) + i.texcoord7().y;
        float z = tex11.SampleLevel(exposureSampler, float2(i.texcoord7().x, row), 0.0).z;
        float span = mat(VertAnimScale) - mat(VertAnimMin);
        float g = saturate((saturate(saturate((z * span) / span) + mat(GradientOffset)) - 0.5) * mat(GradientContrast) + 0.5);

        float4 vertexFresnel = i.texcoord(D4_VFX_FRESNEL);
        float scale = mat(FresnelToggle) > 0.5 ? vertexFresnel.x : 1.0;
        float3 color = (mat(Color2).xyz - mat(Color).xyz) * scale + mat(Color).xyz;
        color = (color - mat(Color3).xyz) * g + mat(Color3).xyz;
        color = mat(UseVertexColor) > 0.5 ? color * i.color0().xyz : color;
        float3 recolored = vfxRecolor<VfxActorSkinned>(color * mat(ColorGlobalTint).xyz);
        float glow = vfxGlow(mat(Emissive) * actor::vfxValues().x, vertexFresnel.y);

        float glowExposed = glow * mat(EmissiveMultiplier);
        float emission = mat(ExposureCompensationEnabled) > 0.5 ? glowExposed / readExposure(tex151, exposureSampler) :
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
