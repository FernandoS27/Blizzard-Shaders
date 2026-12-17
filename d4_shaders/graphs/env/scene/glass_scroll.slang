// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_gbuff_glass_scroll_emissive` (and its scene twin): EnvGlass on
// other UV sets, without the brightness and Helltide, and with a highlight
// swept across the bounds' y and z (env::scrollMaskMap, coloured by env::gradientMap).

#include "prelude.slangh"
__include "graphs/env/scene/variants";

/// EnvGlass's maps a set on (TEXCOORD8-12), and the object position on 7.
public struct GlassScrollLayout
{
    public static env::OwnUvs uvs(Interpolants i)
    {
        return env::glassUvs(i.texcoord8(), i.texcoord9(), i.texcoord10(), i.texcoord11(), i.texcoord12());
    }

    /// The object position's y and z.
    public static float2 objectYz(Interpolants i) { return i.texcoord7().yz; }
};

public struct EnvGlassScroll : ITranslucentGraph
{
    public static Surface evaluate(Interpolants i)
    {
        env::OwnUvs uv = GlassScrollLayout.uvs(i);
        env::Glass g = env::glass(i, uv);
        float a = g.base.a;
        float3 color = env::dyedAlbedo(g.base.rgb, uv.maps.dyeMask, i);

        float3 tint = mat(TranslucencyColor).xyz;
        float3 lit = saturate(tint * g.exponent * color) * (g.glass * a);
        float3 through = (g.glass * (1.0 - a)) * tint;
        float3 clear = ((1.0 - g.glass) * a) * color;

        float3 n = tangentToView(g.normal, i);
        float glint = env::sunGlint(n);
        float rim = (1.0 - g.fresnel) * mat(EmissiveMultiplier);
        float glow = g.glass * (glint * mat(EmissiveMultiplierSun) + rim) * sampleMap(emissiveMaskMap, uv.maps.emissive).x;
        float2 at = (GlassScrollLayout.objectYz(i) - actor::boundsMin().yz) / (actor::boundsMax().yz - actor::boundsMin().yz);
        float highlight = mat(EmissiveAddMultiplier) * glow * sampleMap(env::scrollMaskMap, env::glassScrollUv(at)).x;
        float threshold = ditherThreshold(i.position().xy);

        Surface s;
        s.albedo = clear + through + lit + sampleMap(env::gradientMap, at).xyz * highlight;
        s.roughness = sampleMap(roughness, uv.pick(uv.roughness)).x;
        s.metal = sampleMap(metal, uv.pick(uv.metal)).x;
        s.ao = sampleMap(ao, uv.maps.occlusion(uv.pick(uv.ao))).x;
        s.normal = g.normal;
        s.emission = inverseExposure() * (highlight + glow);
        s.coverage = ditherVisible(i, threshold);
        s.alpha = saturate(saturate(rim - 1.0) + a);
        return s;
    }

    /// EnvGlass's light passing through.
    public static float4 translucency(Surface s, Interpolants i)
    {
        return env::glassLight(env::glass(i, GlassScrollLayout.uvs(i)), i);
    }
};
