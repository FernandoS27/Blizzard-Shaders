// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The editor's and the overrides' plain programs: rough, not metal, on the
// vertex normal.

implementing d4_shaders;
using namespace diablo4;

/// `OVERRIDE_invisibleWithShadows`: black and dark; the alpha test sees 0, so only
/// a negative reference keeps it.
public struct EnvInvisibleWithShadows : IViewGraph
{
    public static Surface evaluate(Interpolants i)
    {
        Surface s;
        s.albedo = 0.0;
        s.roughness = 1.0;
        s.metal = gbuffer::encodeMetal(0.0);
        s.ao = 1.0;
        s.normal = i.viewNormal();
        s.emission = 0.0;
        s.coverage = 1.0;
        s.alpha = 0.0;
        return s;
    }
};

/// `editor_portal_dither`: the albedo, cut by the blue noise stepped each frame
/// (unclamped, unlike the fade's dither).
public struct EnvEditorPortalDither : IViewGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float noise = blueNoiseAt(i.position().xy);
        Surface s;
        s.albedo = sampleMap(albedo, i.texcoord7().xy).xyz;
        s.roughness = 1.0;
        s.metal = gbuffer::encodeMetal(0.0);
        s.ao = 1.0;
        s.normal = i.viewNormal();
        s.emission = 0.0;
        s.coverage = 1.0;
        s.alpha = frac(scene::frameCount() * kGoldenRatio + noise);
        return s;
    }
};
