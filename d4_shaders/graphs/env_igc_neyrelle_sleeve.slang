// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Neyrelle's sleeve (`IGC_BLB_FX_neyrelle_sleeve_vertAnim_vat_soft_body_gbuff_dissolve_doublesided`):
// the world-dyed prop under a dissolve its soft-body VAT drives through TEXCOORD13
// (x the reveal, y a second colour map's share, z a glow boost), with
// EnvPropDissolve's edge colour and glow.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

public struct EnvIgcNeyrelleSleeve : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float4 set0 = i.texcoord9(), set2 = i.texcoord11(), vat = i.texcoord13();
        float4 base = sampleMap(albedo, set0.xy);
        float threshold = ditherThreshold(i.position().xy);
        float2 uv = mat(StandardTextureUVType) == UvSet.First ? set0.xy : float2(0.0, 0.0);

        // The reveal: a mask's blue (13) by the VAT's x, eaten by the alpha map (19).
        float mask = saturate(saturate(exp2(log2(saturate(sampleMap(tex13, i.texcoord12().xy).z)))) *
                              saturate(saturate(vat.x) * 5.0));
        float bite = mat(EnvColorTextureAlphaInfluence) *
                     (mask * lerp(1.0, sampleMap(tex19, i.texcoord10().zw).x, mat(AlphaTextureDissolveContribution)) - 1.0);
        float reveal = bite + 1.0;
        float edge = saturate(-(bite * mat(DissolveEdgeHarshness)));

        bool edgeOn = mat(UseDissolveEdge) > 0.5;
        float glow = env::propGlow(set2.xy, threshold);
        glow = edgeOn ? glow + pow(1.0 - edge, 3.0) * mat(DissolveEmissiveIntensity) : glow;
        glow = (glow * 4.0) * saturate(saturate(vat.z)) + glow;

        float3 color = env::worldDyed(base.rgb, worldPosition(i), viewToWorld(i.viewNormal()), set2.zw);
        color = saturate((mat(EnvWorldDyeActive) > 0.5 ? color : base.rgb) * mat(EnvAlbedoBrightness));
        color = helltideDesaturate(color);
        color = lerp(color, sampleMap(tex15, i.texcoord8().xy).rgb, saturate(saturate(vat.y)) * 0.400000006);
        float3 edgeColor = env::dissolveEdgeColor(edge);

        // The normal map's tilt at 1.5 (its xy folded into one scale).
        float4 t = sampleMap(tex49, i.texcoord8().zw);
        float3 n = unpackNormal(t.xy);

        Surface s;
        s.albedo = edgeOn ? lerp(edgeColor, color, edge) : color;
        s.roughness = roughnessLerp(sampleMap(roughness, uv).x, mat(EnvRoughnessLerp));
        s.metal = boostedMetal(sampleMap(metal, uv).x);
        s.ao = sampleMap(ao, env::occlusionUv(uv, i.texcoord10().xy, set0.zw)).x;
        s.normal = float3(t.x * 3.0 - 1.5, t.y * 3.0 - 1.5, (n.z - 1.0) * 1.5 + 1.0);
        s.emission = mat(ExposureCompensationEnabled) > 0.5 ? env::unexposed(glow) : glow;
        s.coverage = 1.0;
        s.alpha = 1.0 - (reveal < mat(AlphaDissolve) ? 0.0 : 1.0) * reveal;
        return s;
    }
};
