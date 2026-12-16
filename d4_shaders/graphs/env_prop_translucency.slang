// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_opaque_physicalTranslucency`: EnvPropBasic's surface on the UV
// sets one along (the albedo in TEXCOORD7.zw), with the layered blends' light
// passing through. Where UseAlbedoAsTranslucencyColor says, the game takes the
// albedo map's alpha, not its colour, for the light's colour.
// `actor_def_gbuff_glass`: EnvGlass with the props' hit flash.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

public struct EnvPropPhysicalTranslucency : ITranslucentGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float4 uv01 = i.texcoord7(), uv23 = i.texcoord8(), uv45 = i.texcoord9();
        float4 base = sampleMap(albedo, uv01.zw);
        float2 uv = mat(StandardTextureUVType) == UvSet.First ? uv01.zw : float2(0.0, 0.0);
        float3 n = unpackNormal(sampleMap(normal, uv).xy);
        float3 color = env::propAlbedo(base, worldPosition(i), viewToWorld(i.viewNormal()), uv45.xy);

        float threshold = ditherThreshold(i.position().xy);
        float emission = env::propGlow(uv45.zw, threshold);
        emission = mat(ENVEmissiveExposureCompensation) > 0.5 ? env::unexposed(emission) : emission;

        Surface s;
        s.albedo = color;
        s.roughness = roughnessLerp(sampleMap(roughness, uv).x, mat(EnvRoughnessLerp));
        s.metal = boostedMetal(sampleMap(metal, uv).x);
        s.ao = sampleMap(ao, env::occlusionUv(uv, uv23.zw, uv23.xy)).x;
        s.normal = n;
        s.emission = emission;
        s.coverage = ditherVisible(i, threshold);
        s.alpha = base.a;
        env::propHitFlashOn(s, i);
        return s;
    }

    public static float4 translucency(Surface s, Interpolants i)
    {
        Surface alphaColored = s;
        alphaColored.albedo = sampleMap(albedo, i.texcoord7().zw).www;
        return env::layered2Translucency(alphaColored, i.texcoord7().xy);
    }
};

public struct EnvActorGlass : ITranslucentGraph
{
    public static Surface evaluate(Interpolants i)
    {
        Surface s = EnvGlass.evaluate(i);
        env::propHitFlashOn(s, i);
        return s;
    }

    public static float4 translucency(Surface s, Interpolants i) { return EnvGlass.translucency(s, i); }
};

/// `prop_def_gbuff_basic_translucent`: the world-dyed prop with a day/night glow
/// (sharpened where UseSharpen says) and the hit flash; its translucency map
/// (tex104, on the first set) tints the dyed colour, as a banner's does.
public struct EnvPropTranslucent : ITranslucentGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float4 uv01 = i.texcoord7(), uv23 = i.texcoord8(), uv45 = i.texcoord9();
        float4 base = sampleMap(albedo, uv01.zw);
        float2 uv = mat(StandardTextureUVType) == UvSet.First ? uv01.zw : float2(0.0, 0.0);
        float3 dyed = env::worldDyed(base.rgb, worldPosition(i), viewToWorld(i.viewNormal()), uv45.xy);
        float3 color = saturate((mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb) * mat(EnvAlbedoBrightness));
        float threshold = ditherThreshold(i.position().xy);
        float glow = (lerp(mat(EmissiveMultiplierNight), mat(EmissiveMultiplierDay), scene::wetness().x) *
                      mat(EnvEmissiveMultiplier)) * env::sharpenedMask(sampleMap(tex86, uv45.zw).x);

        Surface s;
        s.albedo = helltideDesaturate(color);
        s.roughness = roughnessLerp(sampleMap(roughness, uv).x, mat(EnvRoughnessLerp));
        s.metal = boostedMetal(sampleMap(metal, uv).x);
        s.ao = sampleMap(ao, env::occlusionUv(uv, uv23.zw, uv23.xy)).x;
        s.normal = unpackNormal(sampleMap(normal, uv).xy);
        s.emission = ditheredGlow(glow, threshold);
        s.coverage = ditherVisible(i, threshold);
        s.alpha = base.a;
        env::propHitFlashOn(s, i);
        return s;
    }

    public static float4 translucency(Surface s, Interpolants i)
    {
        float4 uv01 = i.texcoord7();
        float4 base = sampleMap(albedo, uv01.zw);
        float3 color = mat(EnvWorldDyeActive) > 0.5 ?
            env::worldDyed(base.rgb, worldPosition(i), viewToWorld(i.viewNormal()), i.texcoord9().xy) : base.rgb;
        float4 t = sampleMap(tex104, uv01.xy);
        return env::thinTranslucency(t, t.a * color * env::translucencyTint(t));
    }
};
