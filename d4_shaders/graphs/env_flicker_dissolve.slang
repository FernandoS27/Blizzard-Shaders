// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_gbuff_basic_emissive_flicker_dissolve`: the world-dyed props'
// surface with a flickering emissive map, under the props' dissolve and its
// edge; no hit flash, no exposure. RT2.y carries the specular level.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

public struct EnvPropFlickerDissolve : IViewGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float4 uv01 = i.texcoord9(), uv23 = i.texcoord10(), uv45 = i.texcoord11();
        float4 base = sampleMap(albedo, uv01.xy);
        env::Dissolve d = env::dissolveSummed(i, uv23.zw);
        float keep = d.value < d.progress ? 1.0 : 0.0;
        float edge = saturate(mat(DissolveEdgeHarshness) * (d.progress - d.value));

        float mask = env::sharpenedMask(sampleMap(tex86, uv45.zw).x);
        float glow = mask * (mat(EnvEmissiveMultiplier) + mask * env::flicker(i.texcoord12().x));
        float threshold = ditherThreshold(i.position().xy);
        glow = ditheredGlow(glow, threshold);
        bool edgeOn = mat(UseDissolveEdge) > 0.5;

        float3 dyed = env::worldDyed(base.rgb, worldPosition(i), viewToWorld(i.viewNormal()), uv45.xy);
        float3 color = saturate((mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb) * mat(EnvAlbedoBrightness));
        color = helltideDesaturate(color);
        float3 edgeColor = env::dissolveEdgeColor(edge);

        float2 uv = mat(StandardTextureUVType) == UvSet.First ? uv01.xy : float2(0.0, 0.0);
        float visible = ditherVisible(i, threshold);
        float alpha = saturate(mat(AlphaScalar) * base.a);

        Surface s;
        s.albedo = edgeOn ? lerp(edgeColor, color, edge) : color;
        s.roughness = roughnessLerp(sampleMap(roughness, uv).x, mat(EnvRoughnessLerp));
        s.metal = gbuffer::encodeMetalOver(boostedMetal(sampleMap(metal, uv).x), mat(SpecularReflectance));
        s.ao = sampleMap(ao, env::occlusionUv(uv, uv23.xy, uv01.zw)).x;
        s.normal = tangentToView(unpackNormal(sampleMap(normal, uv).xy), i);
        s.emission = edgeOn ? mat(DissolveEmissiveIntensity) * (1.0 - edge) + glow : glow;
        s.coverage = lerp(visible, visible * alpha, mat(EnvAlphaInfluence)) * keep;
        s.alpha = keep;
        return s;
    }
};
