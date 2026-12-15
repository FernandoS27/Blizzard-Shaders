// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Neyrelle's sleeve (`IGC_BLB_FX_neyrelle_sleeve_vertAnim_vat_soft_body_gbuff_dissolve_doublesided`):
// the world-dyed prop under a dissolve its soft-body VAT drives through TEXCOORD13
// (x the reveal, y a second colour map's share, z a glow boost), with
// EnvPropDissolve's edge colour and glow.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

public struct EnvIgcNeyrelleSleeve : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float4 set0 = i.texcoord9(), set2 = i.texcoord11(), vat = i.texcoord13();
        float4 base = d4Sample(albedo, set0.xy);
        float threshold = d4DitherThreshold(i.position().xy);
        float2 uv = mat(StandardTextureUVType) == 0.0 ? set0.xy : float2(0.0, 0.0);

        // The reveal: a mask's blue (13) by the VAT's x, eaten by the alpha map (19).
        float mask = saturate(saturate(exp2(log2(saturate(d4Sample(tex13, i.texcoord12().xy).z)))) *
                              saturate(saturate(vat.x) * 5.0));
        float bite = mat(EnvColorTextureAlphaInfluence) *
                     (mask * lerp(1.0, d4Sample(tex19, i.texcoord10().zw).x, mat(AlphaTextureDissolveContribution)) - 1.0);
        float reveal = bite + 1.0;
        float edge = saturate(-(bite * mat(DissolveEdgeHarshness)));

        bool edgeOn = mat(UseDissolveEdge) > 0.5;
        float glow = d4PropGlow(set2.xy, threshold);
        glow = edgeOn ? glow + pow(1.0 - edge, 3.0) * mat(DissolveEmissiveIntensity) : glow;
        glow = (glow * 4.0) * saturate(saturate(vat.z)) + glow;

        float3 color = d4WorldDye(base.rgb, d4WorldPosition(i), d4ViewToWorld(i.viewNormal()), set2.zw);
        color = saturate((mat(EnvWorldDyeActive) > 0.5 ? color : base.rgb) * mat(EnvAlbedoBrightness));
        color = lerp(color, saturate(d4LumaRec709(color)), mat(EnvDoHelltideMods) * d4HelltideDesaturation());
        color = lerp(color, d4Sample(tex15, i.texcoord8().xy).rgb, saturate(saturate(vat.y)) * 0.400000006);
        float3 edgeColor = mat(AlphaDissolveEdgeColor).xyz;
        if (mat(DissolveEdgeColorMode) == 1.0)
        {
            float2 at = float2(1.0 - edge, mat(AlphaDissolveEdgeColorGradientV));
            float2 g = d4GradientScale();
            edgeColor = tex89.SampleGrad(gradientSampler, at, d4DdxCoarse(at) * g.x, d4DdyCoarse(at) * g.y).xyz;
        }

        // The normal map's tilt at 1.5 (its xy folded into one scale).
        float4 t = d4Sample(tex49, i.texcoord8().zw);
        float3 n = d4UnpackNormal(t.xy);

        D4Surface s;
        s.albedo = edgeOn ? lerp(edgeColor, color, edge) : color;
        s.roughness = d4RoughnessLerp(d4Sample(roughness, uv).x, mat(EnvRoughnessLerp));
        s.metal = saturate(d4Sample(metal, uv).x * 1.20000005);
        s.ao = d4Sample(ao, d4AoUv(uv, i.texcoord10().xy, set0.zw)).x;
        s.normal = float3(t.x * 3.0 - 1.5, t.y * 3.0 - 1.5, (n.z - 1.0) * 1.5 + 1.0);
        s.emission = mat(ExposureCompensationEnabled) > 0.5 ? d4Unexposed(glow) : glow;
        s.coverage = 1.0;
        s.alpha = 1.0 - (reveal < mat(AlphaDissolve) ? 0.0 : 1.0) * reveal;
        return s;
    }
};
