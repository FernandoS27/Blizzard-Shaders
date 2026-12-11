// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The props' surfaces beyond the standard one: the blue-noise alpha test and
// the variants that differ from `prop_def_gbuff_basic` in a node or two.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// The dither's noise before it is kept off 0 and 1: the blue noise stepped by
/// the golden ratio each frame (d4DitherThreshold's source).
float d4DitherNoise(float2 screen)
{
    float noise = blueNoise.SampleLevel(d4Sampler1, screen * 0.015625, 0.0).x;
    return frac(d4FrameCount() * 1.61802995 + noise);
}

/// `prop_def_gbuff_basic_bluenoise_alphatest`: the props' colour and hit flash
/// (its rim from the normal taken through the tangent frame twice), the
/// emissive map, and an alpha the blue noise eats into.
public struct EnvPropBlueNoise : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float4 uv01 = i.texcoord7(), uv23 = i.texcoord8();
        float4 base = d4Sample(albedo, uv01.xy);
        float2 uv = mat(StandardTextureUVType) == 0.0 ? uv01.xy : float2(0.0, 0.0);
        float3 n = d4UnpackNormal(d4Sample(normal, uv).xy);
        float3 color = d4PropAlbedo(base, d4WorldPosition(i), d4ViewToWorld(i.viewNormal()), uv23.zw);
        float threshold = d4DitherThreshold(i.position().xy);

        D4Surface s;
        s.albedo = color;
        s.roughness = d4RoughnessLerp(d4Sample(roughness, uv).x, mat(EnvRoughnessLerp));
        s.metal = saturate(d4Sample(metal, uv).x * 1.20000005);
        s.ao = d4Sample(ao, d4AoUv(uv, uv23.xy, uv01.zw)).x;
        s.normal = n;
        s.emission = d4PropGlow(i.texcoord9().xy, threshold);
        s.coverage = d4DitherVisible(i, threshold);
        s.alpha = saturate(d4DitherNoise(i.position().xy) * -0.899999976 * mat(BluenoiseAlphaMult) + base.a);
        d4PropHitFlashWith(s, d4TangentToView(d4TangentToView(n, i), i), i);
        return s;
    }
};

/// Where a prop's three UV sets start: a vertex animation's own interpolants
/// push them up from TEXCOORD7.
public interface IPropSets
{
    /// The albedo's UV (xy) and the occlusion's second set (zw).
    static float4 set0(D4Interpolants i);
    /// The occlusion's first set (xy) and the world dye's mask (zw).
    static float4 set1(D4Interpolants i);
    /// The emissive map's UV (xy).
    static float4 set2(D4Interpolants i);
}

public struct PropSetsAt7 : IPropSets
{
    static float4 set0(D4Interpolants i) { return i.texcoord7(); }
    static float4 set1(D4Interpolants i) { return i.texcoord8(); }
    static float4 set2(D4Interpolants i) { return i.texcoord9(); }
}

public struct PropSetsAt8 : IPropSets
{
    static float4 set0(D4Interpolants i) { return i.texcoord8(); }
    static float4 set1(D4Interpolants i) { return i.texcoord9(); }
    static float4 set2(D4Interpolants i) { return i.texcoord10(); }
}

public struct PropSetsAt9 : IPropSets
{
    static float4 set0(D4Interpolants i) { return i.texcoord9(); }
    static float4 set1(D4Interpolants i) { return i.texcoord10(); }
    static float4 set2(D4Interpolants i) { return i.texcoord11(); }
}

public struct PropSetsAt10 : IPropSets
{
    static float4 set0(D4Interpolants i) { return i.texcoord10(); }
    static float4 set1(D4Interpolants i) { return i.texcoord11(); }
    static float4 set2(D4Interpolants i) { return i.texcoord12(); }
}

/// The world-dyed surface on @p S's sets, no HSV shift and no hit flash; the
/// caller sets the emission.
D4Surface d4DyedSurface<S : IPropSets>(D4Interpolants i, float threshold)
{
    float4 set0 = S.set0(i), set1 = S.set1(i);
    float4 base = d4Sample(albedo, set0.xy);
    float3 dyed = d4WorldDye(base.rgb, d4WorldPosition(i), d4ViewToWorld(i.viewNormal()), set1.zw);
    float3 color = saturate((mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb) * mat(EnvAlbedoBrightness));
    float2 uv = mat(StandardTextureUVType) == 0.0 ? set0.xy : float2(0.0, 0.0);

    D4Surface s;
    s.albedo = lerp(color, saturate(d4LumaRec709(color)), mat(EnvDoHelltideMods) * d4HelltideDesaturation());
    s.roughness = d4RoughnessLerp(d4Sample(roughness, uv).x, mat(EnvRoughnessLerp));
    s.metal = saturate(d4Sample(metal, uv).x * 1.20000005);
    s.ao = d4Sample(ao, d4AoUv(uv, set1.xy, set0.zw)).x;
    s.normal = d4UnpackNormal(d4Sample(normal, uv).xy);
    s.emission = 0.0;
    s.coverage = d4DitherVisible(i, threshold);
    s.alpha = base.a;
    return s;
}

/// The vertex-animated props (`*_vat_rigid_body_dynamic*`, `*_vrig_flutter`):
/// the world-dyed surface and the emissive map.
public struct EnvPropDyed<S : IPropSets> : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float threshold = d4DitherThreshold(i.position().xy);
        D4Surface s = d4DyedSurface<S>(i, threshold);
        s.emission = d4PropGlow(S.set2(i).xy, threshold);
        return s;
    }
};

/// `*_vat_soft_body_deformation`: EnvPropDyed's surface with the hit flash.
public struct EnvPropDyedFlash<S : IPropSets> : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        D4Surface s = EnvPropDyed<S>.evaluate(i);
        d4PropHitFlashOn(s, i);
        return s;
    }
};

/// `scene_def_gbuff_basic_vertexAnim_buoyancy`: the world-dyed surface without a glow.
public struct EnvSceneDyed<S : IPropSets> : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        return d4DyedSurface<S>(i, d4DitherThreshold(i.position().xy));
    }
};

/// The props' hit flash for a rim already computed (d4PropHitFlash's tail).
D4PropHitFlash d4PropHitFlashAt(float fresnel)
{
    float4 flash = d4HitFlash(), shape = d4HitFlashTintShape();
    D4PropHitFlash h;
    h.strength = flash.w * pow(saturate(d4HitFlashRide(flash.z, fresnel)), flash.y) * flash.x;
    h.strength = lerp(h.strength, h.strength * (shape.z + 1.0), d4Wetness().x);
    h.tint = saturate(lerp(float3(1.0, 1.0, 1.0), d4HitFlashTint(), pow(saturate(d4HitFlashRide(shape.y, fresnel)), flash.y)));
    return h;
}

/// `actor_opaque_pbr` and its blockout: a plain PBR surface whose colour is
/// scaled by ColorIntensity, clamped to @p lowest..100, after the hit flash
/// (always on; its rim the vertex normal, shrunk by HitFlashNormalMapInfluence).
D4Surface d4ActorPbr(D4Interpolants i, float lowest)
{
    float4 uv01 = i.texcoord7(), uv23 = i.texcoord8(), uv45 = i.texcoord9();
    float3 n = i.viewNormal();
    float3 rim = n - mat(HitFlashNormalMapInfluence) * n;
    float fresnel = saturate(pow(abs(dot(normalize(-i.viewPosition()), rim)), mat(HitFlashFresnelPower)) *
                             mat(HitFlashFresnelSlope));
    D4PropHitFlash hit = d4PropHitFlashAt(fresnel);
    float4 base = d4Sample(albedo, uv01.zw);
    float3 flashColor = mat(ColorHitflashEnabled) > 0.5 ? d4HitFlashColor() : float3(0.0, 0.0, 0.0);

    D4Surface s;
    s.albedo = clamp(mat(ColorIntensity), lowest, 100.0) * lerp(hit.tint * base.rgb, flashColor, saturate(hit.strength));
    s.roughness = d4Sample(roughness, uv45.zw).x;
    s.metal = d4Sample(metal, uv01.xy).x;
    s.ao = d4Sample(ao, uv23.xy).x;
    s.normal = d4UnpackNormal(d4Sample(normal, uv23.zw).xy);
    s.emission = (d4Sample(tex86, uv45.xy).x * mat(EmissiveMultiplier) + hit.strength) /
                 tex151.Sample(exposureSampler, float2(0.0, 0.0)).x;
    s.coverage = d4DitherVisible(i, d4DitherThreshold(i.position().xy));
    s.alpha = base.a;
    return s;
}

public struct EnvActorPbr : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i) { return d4ActorPbr(i, 1.0); }
};

public struct EnvActorBlockout : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i) { return d4ActorPbr(i, 0.0); }
};

/// `prop_def_gbuff_basic_bluenoise_alphatest_dissolve`: the props' world-dyed
/// colour (no HSV shift) and hit flash, cut by the dissolve (EnvPropDissolve's,
/// without its edge) and eaten into by the blue noise.
public struct EnvPropBlueNoiseDissolve : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float4 uv01 = i.texcoord9(), uv23 = i.texcoord10(), uv45 = i.texcoord11();
        float4 base = d4Sample(albedo, uv01.xy);
        float2 uv = mat(StandardTextureUVType) == 0.0 ? uv01.xy : float2(0.0, 0.0);
        float3 dyed = d4WorldDye(base.rgb, d4WorldPosition(i), d4ViewToWorld(i.viewNormal()), uv45.xy);
        float3 color = saturate((mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb) * mat(EnvAlbedoBrightness));
        D4Dissolve d = d4Dissolve(i, uv23.zw);
        float keep = d.value < d.progress ? 1.0 : 0.0;
        float threshold = d4DitherThreshold(i.position().xy);

        D4Surface s;
        s.albedo = lerp(color, saturate(d4LumaRec709(color)), mat(EnvDoHelltideMods) * d4HelltideDesaturation());
        s.roughness = d4RoughnessLerp(d4Sample(roughness, uv).x, mat(EnvRoughnessLerp));
        s.metal = saturate(d4Sample(metal, uv).x * 1.20000005);
        s.ao = d4Sample(ao, d4AoUv(uv, uv23.xy, uv01.zw)).x;
        s.normal = d4UnpackNormal(d4Sample(normal, uv).xy);
        s.emission = d4PropGlow(uv45.zw, threshold);
        s.coverage = d4DitherVisible(i, threshold) * keep;
        s.alpha = saturate(d4DitherNoise(i.position().xy) * -0.899999976 * mat(BluenoiseAlphaMult) +
                           lerp(1.0, base.a, mat(EnvColorTextureAlphaInfluence)) * keep);
        d4PropHitFlashOn(s, i);
        return s;
    }
};

/// `prop_def_gbuff_basic_alphatest_doublesided`: the scenes' world-dyed, HSV
/// shifted surface (EnvWorldDyeHsv) with the props' hit flash.
public struct EnvPropWorldDyeHsv : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        D4Surface s = EnvWorldDyeHsv.evaluate(i);
        d4PropHitFlashOn(s, i);
        return s;
    }
};
