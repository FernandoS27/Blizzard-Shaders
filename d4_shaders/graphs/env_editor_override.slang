// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The editor's and the overrides' plain programs: rough, not metal, on the
// vertex normal.

implementing d4_shaders;

/// `OVERRIDE_invisibleWithShadows`: black and dark; the alpha test sees 0, so only
/// a negative reference keeps it.
public struct EnvInvisibleWithShadows : ID4ViewGraph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        D4Surface s;
        s.albedo = 0.0;
        s.roughness = 1.0;
        s.metal = d4EncodeMetal(0.0);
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
public struct EnvEditorPortalDither : ID4ViewGraph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float noise = blueNoise.SampleLevel(d4Sampler1, i.position().xy * 0.015625, 0.0).x;
        D4Surface s;
        s.albedo = d4Sample(albedo, i.texcoord7().xy).xyz;
        s.roughness = 1.0;
        s.metal = d4EncodeMetal(0.0);
        s.ao = 1.0;
        s.normal = i.viewNormal();
        s.emission = 0.0;
        s.coverage = 1.0;
        s.alpha = frac(d4FrameCount() * 1.61802995 + noise);
        return s;
    }
};
