// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The sky's domes (V5 round 4, fork K) under roots/sky/sky_ps.slang: the atmosphere and the
// stars (nodes/sky/atmosphere.slang), by each shader's own mix.

#include "prelude.slangh"

/// `sky`: the atmosphere along the view ray and the night's stars, opaque.
public struct SkyAtmosphere : ISkyGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float3 dir = normalize(i.viewPosition());
        return float4(sky::scatter(dir) + sky::starLight(dir, sky::night()), 1.0);
    }
};

/// `sky_blizzcon2019`: the atmosphere turned in HSV, the stars to the power `contrast` coming
/// out by night up the alpha ramp, which is also the alpha.
public struct SkyGraded : ISkyGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float3 v = i.viewPosition();
        float3 dir = normalize(v);
        float a = sky::heightRamp(sky::worldHeight(v), mat(EnvAlphaStartMin), mat(EnvAlphaStartMax));
        float3 hsv = hsvShift(rgbToHsv(sky::scatter(dir)), mat(HSVHueShift), mat(HSVSaturation), mat(HSVValue));
        float3 stars = powExp2(sky::starLight(dir, 1.0), mat(Contrast)) * smoothScaled(a, sky::night());
        return float4(hsvToRgb(hsv) + stars, smoothCurve(a));
    }
};

/// `sky_bg`: the raised dome toward the effects' fog (sky::background), opaque.
public struct SkyBackground : ISkyGraph
{
    public static float4 evaluate(Interpolants i) { return float4(sky::background(i.viewPosition()), 1.0); }
};

/// `sky_bg_fogged`: sky_bg's dome seen through the effects' fog to the vertex.
public struct SkyBackgroundFogged : ISkyGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float3 v = i.viewPosition();
        return float4(forward::fogged(sky::background(v), i.fog().x, VfxForwardLayout.fogDensity(i), v), 1.0);
    }
};

/// `IGC_sla_sky_bg`: the raised dome's atmosphere and the stars, toward a fixed fog colour by
/// Env Distance Fog Effect, opaque.
public struct SkyCinematicBackground : ISkyGraph
{
    /// The fog's colour [inferred: the cinematic's, baked into the shader].
    static const float3 kFogColor = float3(0.069727004, 0.103634, 0.119264);

    public static float4 evaluate(Interpolants i)
    {
        float3 v = i.viewPosition();
        float a = sky::heightRamp(sky::worldHeight(v), mat(EnvAlphaStartMin), mat(EnvAlphaStartMax));
        float3 c = sky::scatter(normalize(sky::raised(v, mat(Offset)))) +
                   sky::starLight(normalize(v), smoothScaled(a, sky::night()));
        return float4((kFogColor - c) * mat(EnvDistanceFogEffect) + c, 1.0);
    }
};
