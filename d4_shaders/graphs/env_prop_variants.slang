// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The props' surfaces beyond the standard one: the blue-noise alpha test and
// the variants that differ from `prop_def_gbuff_basic` in a node or two.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

/// `prop_def_gbuff_basic_bluenoise_alphatest`: the props' colour and hit flash
/// (its rim from the normal taken through the tangent frame twice), the
/// emissive map, and an alpha the blue noise eats into.
public struct EnvPropBlueNoise : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float4 uv01 = i.texcoord7(), uv23 = i.texcoord8();
        float4 base = sampleMap(albedo, uv01.xy);
        float2 uv = mat(StandardTextureUVType) == UvSet.First ? uv01.xy : float2(0.0, 0.0);
        float3 n = unpackNormal(sampleMap(normal, uv).xy);
        float3 color = env::propAlbedo(base, worldPosition(i), viewToWorld(i.viewNormal()), uv23.zw);
        float threshold = ditherThreshold(i.position().xy);

        Surface s;
        s.albedo = color;
        s.roughness = roughnessLerp(sampleMap(roughness, uv).x, mat(EnvRoughnessLerp));
        s.metal = boostedMetal(sampleMap(metal, uv).x);
        s.ao = sampleMap(ao, env::occlusionUv(uv, uv23.xy, uv01.zw)).x;
        s.normal = n;
        s.emission = env::propGlow(i.texcoord9().xy, threshold);
        s.coverage = ditherVisible(i, threshold);
        s.alpha = saturate(blueNoiseAlphaCut(ditherNoise(i.position().xy)) + base.a);
        env::propHitFlashWith(s, tangentToView(tangentToView(n, i), i), i);
        return s;
    }
};

/// Where a prop's three UV sets start: a vertex animation's own interpolants
/// push them up from TEXCOORD7.
public interface IPropSets
{
    /// The albedo's UV (xy) and the occlusion's second set (zw).
    static float4 set0(Interpolants i);
    /// The occlusion's first set (xy) and the world dye's mask (zw).
    static float4 set1(Interpolants i);
    /// The emissive map's UV (xy).
    static float4 set2(Interpolants i);
}

public struct PropSetsAt7 : IPropSets
{
    static float4 set0(Interpolants i) { return i.texcoord7(); }
    static float4 set1(Interpolants i) { return i.texcoord8(); }
    static float4 set2(Interpolants i) { return i.texcoord9(); }
}

public struct PropSetsAt8 : IPropSets
{
    static float4 set0(Interpolants i) { return i.texcoord8(); }
    static float4 set1(Interpolants i) { return i.texcoord9(); }
    static float4 set2(Interpolants i) { return i.texcoord10(); }
}

public struct PropSetsAt9 : IPropSets
{
    static float4 set0(Interpolants i) { return i.texcoord9(); }
    static float4 set1(Interpolants i) { return i.texcoord10(); }
    static float4 set2(Interpolants i) { return i.texcoord11(); }
}

public struct PropSetsAt10 : IPropSets
{
    static float4 set0(Interpolants i) { return i.texcoord10(); }
    static float4 set1(Interpolants i) { return i.texcoord11(); }
    static float4 set2(Interpolants i) { return i.texcoord12(); }
}

namespace diablo4::env
{
/// The world-dyed surface on @p S's sets, no HSV shift and no hit flash; the
/// caller sets the emission.
Surface dyedSurface<S : IPropSets>(Interpolants i, float threshold)
{
    float4 set0 = S.set0(i), set1 = S.set1(i);
    float4 base = sampleMap(albedo, set0.xy);
    float3 dyed = worldDyed(base.rgb, worldPosition(i), viewToWorld(i.viewNormal()), set1.zw);
    float3 color = saturate((mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb) * mat(EnvAlbedoBrightness));
    float2 uv = mat(StandardTextureUVType) == UvSet.First ? set0.xy : float2(0.0, 0.0);

    Surface s;
    s.albedo = helltideDesaturate(color);
    s.roughness = roughnessLerp(sampleMap(roughness, uv).x, mat(EnvRoughnessLerp));
    s.metal = boostedMetal(sampleMap(metal, uv).x);
    s.ao = sampleMap(ao, occlusionUv(uv, set1.xy, set0.zw)).x;
    s.normal = unpackNormal(sampleMap(normal, uv).xy);
    s.emission = 0.0;
    s.coverage = ditherVisible(i, threshold);
    s.alpha = base.a;
    return s;
}

/// The props' hit flash for a rim already computed (propHitFlash's tail).
PropHitFlash propHitFlashAt(float fresnel)
{
    float4 flash = actor::hitFlash(), shape = actor::hitFlashTintShape();
    PropHitFlash hit;
    hit.strength = flash.w * pow(saturate(hitFlashRide(flash.z, fresnel)), flash.y) * flash.x;
    hit.strength = lerp(hit.strength, hit.strength * (shape.z + 1.0), scene::wetness().x);
    hit.tint = saturate(lerp(float3(1.0, 1.0, 1.0), actor::hitFlashTint(), pow(saturate(hitFlashRide(shape.y, fresnel)), flash.y)));
    return hit;
}

/// `actor_opaque_pbr` and its blockout: a plain PBR surface whose colour is
/// scaled by ColorIntensity, clamped to @p lowest..100, after the hit flash
/// (always on; its rim the vertex normal, shrunk by HitFlashNormalMapInfluence).
Surface actorPbr(Interpolants i, float lowest)
{
    float4 uv01 = i.texcoord7(), uv23 = i.texcoord8(), uv45 = i.texcoord9();
    float3 viewNormal = i.viewNormal();
    float3 rim = viewNormal - mat(HitFlashNormalMapInfluence) * viewNormal;
    float fresnel = saturate(pow(abs(dot(normalize(-i.viewPosition()), rim)), mat(HitFlashFresnelPower)) *
                             mat(HitFlashFresnelSlope));
    PropHitFlash hit = propHitFlashAt(fresnel);
    float4 base = sampleMap(albedo, uv01.zw);
    float3 flashColor = mat(ColorHitflashEnabled) > 0.5 ? actor::hitFlashColor() : float3(0.0, 0.0, 0.0);

    Surface s;
    s.albedo = clamp(mat(ColorIntensity), lowest, 100.0) * lerp(hit.tint * base.rgb, flashColor, saturate(hit.strength));
    s.roughness = sampleMap(roughness, uv45.zw).x;
    s.metal = sampleMap(metal, uv01.xy).x;
    s.ao = sampleMap(ao, uv23.xy).x;
    s.normal = unpackNormal(sampleMap(normal, uv23.zw).xy);
    s.emission = (sampleMap(tex86, uv45.xy).x * mat(EmissiveMultiplier) + hit.strength) /
                 tex151.Sample(exposureSampler, float2(0.0, 0.0)).x;
    s.coverage = ditherVisible(i, ditherThreshold(i.position().xy));
    s.alpha = base.a;
    return s;
}
} // namespace diablo4::env

/// The vertex-animated props (`*_vat_rigid_body_dynamic*`, `*_vrig_flutter`):
/// the world-dyed surface and the emissive map.
public struct EnvPropDyed<S : IPropSets> : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float threshold = ditherThreshold(i.position().xy);
        Surface s = env::dyedSurface<S>(i, threshold);
        s.emission = env::propGlow(S.set2(i).xy, threshold);
        return s;
    }
};

/// `*_vat_soft_body_deformation`: EnvPropDyed's surface with the hit flash.
public struct EnvPropDyedFlash<S : IPropSets> : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        Surface s = EnvPropDyed<S>.evaluate(i);
        env::propHitFlashOn(s, i);
        return s;
    }
};

/// `scene_def_gbuff_basic_vertexAnim_buoyancy`: the world-dyed surface without a glow.
public struct EnvSceneDyed<S : IPropSets> : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        return env::dyedSurface<S>(i, ditherThreshold(i.position().xy));
    }
};

public struct EnvActorPbr : IGraph
{
    public static Surface evaluate(Interpolants i) { return env::actorPbr(i, 1.0); }
};

public struct EnvActorBlockout : IGraph
{
    public static Surface evaluate(Interpolants i) { return env::actorPbr(i, 0.0); }
};

/// `prop_def_gbuff_basic_bluenoise_alphatest_dissolve`: the props' world-dyed
/// colour (no HSV shift) and hit flash, cut by the dissolve (EnvPropDissolve's,
/// without its edge) and eaten into by the blue noise.
public struct EnvPropBlueNoiseDissolve : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float4 uv01 = i.texcoord9(), uv23 = i.texcoord10(), uv45 = i.texcoord11();
        float4 base = sampleMap(albedo, uv01.xy);
        float2 uv = mat(StandardTextureUVType) == UvSet.First ? uv01.xy : float2(0.0, 0.0);
        float3 dyed = env::worldDyed(base.rgb, worldPosition(i), viewToWorld(i.viewNormal()), uv45.xy);
        float3 color = saturate((mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb) * mat(EnvAlbedoBrightness));
        env::Dissolve dissolve = env::dissolve(i, uv23.zw);
        float keep = dissolve.value < dissolve.progress ? 1.0 : 0.0;
        float threshold = ditherThreshold(i.position().xy);

        Surface s;
        s.albedo = helltideDesaturate(color);
        s.roughness = roughnessLerp(sampleMap(roughness, uv).x, mat(EnvRoughnessLerp));
        s.metal = boostedMetal(sampleMap(metal, uv).x);
        s.ao = sampleMap(ao, env::occlusionUv(uv, uv23.xy, uv01.zw)).x;
        s.normal = unpackNormal(sampleMap(normal, uv).xy);
        s.emission = env::propGlow(uv45.zw, threshold);
        s.coverage = ditherVisible(i, threshold) * keep;
        s.alpha = saturate(blueNoiseAlphaCut(ditherNoise(i.position().xy)) +
                           lerp(1.0, base.a, mat(EnvColorTextureAlphaInfluence)) * keep);
        env::propHitFlashOn(s, i);
        return s;
    }
};

/// `prop_def_gbuff_basic_alphatest_doublesided`: the scenes' world-dyed, HSV
/// shifted surface (EnvWorldDyeHsv) with the props' hit flash.
public struct EnvPropWorldDyeHsv : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        Surface s = EnvWorldDyeHsv.evaluate(i);
        env::propHitFlashOn(s, i);
        return s;
    }
};
