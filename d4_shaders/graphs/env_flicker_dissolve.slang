// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_gbuff_basic_emissive_flicker_dissolve`: the world-dyed props'
// surface with a flickering emissive map, under the props' dissolve and its
// edge; no hit flash, no exposure. RT2.y carries the specular level.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

public struct EnvPropFlickerDissolve : ID4ViewGraph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float4 uv01 = i.texcoord9(), uv23 = i.texcoord10(), uv45 = i.texcoord11();
        float4 base = d4Sample(albedo, uv01.xy);
        D4Dissolve d = d4DissolveSummed(i, uv23.zw);
        float keep = d.value < d.progress ? 1.0 : 0.0;
        float edge = saturate(mat(DissolveEdgeHarshness) * (d.progress - d.value));

        float mask = d4SharpenedMask(d4Sample(tex86, uv45.zw).x);
        float glow = mask * (mat(EnvEmissiveMultiplier) + mask * d4EnvFlicker(i.texcoord12().x));
        float threshold = d4DitherThreshold(i.position().xy);
        glow = d4DitheredGlow(glow, threshold);
        bool edgeOn = mat(UseDissolveEdge) > 0.5;

        float3 dyed = d4WorldDye(base.rgb, d4WorldPosition(i), d4ViewToWorld(i.viewNormal()), uv45.xy);
        float3 color = saturate((mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb) * mat(EnvAlbedoBrightness));
        color = d4HelltideDesaturate(color);
        float3 edgeColor = d4DissolveEdgeColor(edge);

        float2 uv = mat(StandardTextureUVType) == 0.0 ? uv01.xy : float2(0.0, 0.0);
        float visible = d4DitherVisible(i, threshold);
        float alpha = saturate(mat(AlphaScalar) * base.a);

        D4Surface s;
        s.albedo = edgeOn ? lerp(edgeColor, color, edge) : color;
        s.roughness = d4RoughnessLerp(d4Sample(roughness, uv).x, mat(EnvRoughnessLerp));
        s.metal = d4EncodeMetalOver(d4BoostedMetal(d4Sample(metal, uv).x), mat(SpecularReflectance));
        s.ao = d4Sample(ao, d4AoUv(uv, uv23.xy, uv01.zw)).x;
        s.normal = d4TangentToView(d4UnpackNormal(d4Sample(normal, uv).xy), i);
        s.emission = edgeOn ? mat(DissolveEmissiveIntensity) * (1.0 - edge) + glow : glow;
        s.coverage = lerp(visible, visible * alpha, mat(EnvAlphaInfluence)) * keep;
        s.alpha = keep;
        return s;
    }
};
