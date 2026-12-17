// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Neyrelle's sleeve (`IGC_BLB_FX_neyrelle_sleeve_vertAnim_vat_soft_body_gbuff_dissolve_doublesided`):
// the world-dyed prop under a dissolve its soft-body VAT drives through TEXCOORD13
// (x the reveal, y a second colour map's share, z a glow boost), with
// EnvPropDissolve's edge colour and glow.

#include "prelude.slangh"

/// The sleeve's sets: the colour and the normal on TEXCOORD8, the albedo and the
/// occlusion's second set on 9, its third and the alpha map on 10, the emissive and the
/// dye's mask on 11, the mask on 12.xy; the VAT's values on 13.
public struct NeyrelleSleeveUvs
{
    public env::Uvs maps;
    public float2 color, normal, alpha, mask;
    public float4 vat;

    public __init(Interpolants i)
    {
        split(i.texcoord8(), color, normal);
        split(i.texcoord9(), maps.albedo, maps.aoSecond);
        split(i.texcoord10(), maps.aoThird, alpha);
        split(i.texcoord11(), maps.emissive, maps.dyeMask);
        mask = i.texcoord12().xy;
        vat = i.texcoord13();
    }
};

public struct EnvIgcNeyrelleSleeve : IGraph
{
    static const float kRevealGain = 5.0, kEdgeGlowPower = 3.0, kVatGlowGain = 4.0, kVatColorShare = 0.4;
    /// The normal map's tilt, its xy folded into one scale (twice the tilt).
    static const float kTilt = 1.5, kTiltRange = 3.0;

    public static Surface evaluate(Interpolants i)
    {
        NeyrelleSleeveUvs at = NeyrelleSleeveUvs(i);
        float4 vat = at.vat;
        float4 base = sampleMap(albedo, at.maps.albedo);
        float threshold = ditherThreshold(i.position().xy);
        float2 uv = at.maps.standard();

        // The reveal: a mask's blue by the VAT's x, eaten by the alpha map.
        float mask = saturate(saturate(exp2(log2(saturate(sampleMap(env::sleeveMaskMap, at.mask).z)))) *
                              saturate(saturate(vat.x) * kRevealGain));
        float bite = mat(EnvColorTextureAlphaInfluence) *
                     (mask * lerp(1.0, sampleMap(env::alphaTestMap, at.alpha).x, mat(AlphaTextureDissolveContribution)) - 1.0);
        float reveal = bite + 1.0;
        float edge = saturate(-(bite * mat(DissolveEdgeHarshness)));

        bool edgeOn = matOn(UseDissolveEdge);
        float glow = env::propGlow(at.maps.emissive, threshold);
        glow = edgeOn ? glow + pow(1.0 - edge, kEdgeGlowPower) * mat(DissolveEmissiveIntensity) : glow;
        glow = (glow * kVatGlowGain) * saturate(saturate(vat.z)) + glow;

        float3 color = saturate(env::dyedAlbedo(base.rgb, at.maps.dyeMask, i) * mat(EnvAlbedoBrightness));
        color = helltideDesaturate(color);
        color = lerp(color, sampleMap(env::sleeveColorMap, at.color).rgb, saturate(saturate(vat.y)) * kVatColorShare);
        float3 edgeColor = env::dissolveEdgeColor(edge);

        float4 t = sampleMap(env::sleeveNormalMap, at.normal);
        float3 n = unpackNormal(t.xy);

        Surface s;
        s.albedo = edgeOn ? lerp(edgeColor, color, edge) : color;
        s.roughness = roughnessLerp(sampleMap(roughness, uv).x, mat(EnvRoughnessLerp));
        s.metal = boostedMetal(sampleMap(metal, uv).x);
        s.ao = sampleMap(ao, at.maps.occlusion(uv)).x;
        s.normal = float3(t.x * kTiltRange - kTilt, t.y * kTiltRange - kTilt, (n.z - 1.0) * kTilt + 1.0);
        s.emission = matOn(ExposureCompensationEnabled) ? unexposed(glow) : glow;
        s.coverage = 1.0;
        s.alpha = 1.0 - (reveal < mat(AlphaDissolve) ? 0.0 : 1.0) * reveal;
        return s;
    }
};
