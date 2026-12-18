// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gsoft_basic_vtex`: EnvBasicVtex's surface as a soft one.

#include "prelude.slangh"
__include "graphs/env/scene/basic_vtex";

/// EnvBasicVtex with the virtual texture laid on only where the draw has one (CBAppearance
/// 11.w), and the soft forms' HSV shift before the brightness.
public struct EnvSoftBasicVtex<L : IVtexVariant> : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        VtexUvs at = L.uvs(i);
        float4 base = sampleMap(albedo, at.maps.albedo);
        float2 uv = at.maps.standard();
        float3 n = unpackNormal(sampleMap(normal, uv).xy);
        float facing = saturate((saturate(dot(float3(mat(EnvDirX), mat(EnvDirY), mat(EnvDirZ)),
                                              viewToWorld(tangentToView(n, i)))) + mat(EnvBlendBias)) * 2.0);
        float height = saturate(L.height(at, base) * mat(EnvHeightMapIntensity1));
        float blend = saturate(saturate(saturate(facing - height) * mat(EnvBlendPower)));
        float3 c = env::dyedAlbedo(base.rgb, at.maps.dyeMask, i);

        env::VirtualLayer vt = env::virtualLayer(i);
        bool laid = env::hasVirtualTexture();
        float roughnessMap = sampleMap(roughness, uv).x;
        float metalMap = sampleMap(metal, uv).x;
        float aoMap = sampleMap(ao, at.maps.occlusion(uv)).x;
        float occlusion = laid ? lerp(aoMap, vt.ao, blend) : aoMap;
        float threshold = ditherThreshold(i.position().xy);

        Surface s;
        s.albedo = env::softAlbedo(laid ? lerp(c, vt.albedo, blend) : c, base.a);
        s.roughness = roughnessLerp(laid ? lerp(roughnessMap, vt.roughMetal.x, blend) : roughnessMap,
                                    mat(EnvRoughnessLerp));
        s.metal = boostedMetal(laid ? lerp(metalMap, vt.roughMetal.y, blend) : metalMap);
        s.ao = matOn(EnableAppearanceVAO) ? min(occlusion, i.color0().x) : occlusion;
        s.normal = laid ? lerp(n, vt.normal, blend) : n;
        s.emission = env::propGlow(at.maps.emissive, threshold);
        s.coverage = i.color1().x >= threshold ? 1.0 : 0.0;
        s.alpha = base.a;
        return s;
    }
};
