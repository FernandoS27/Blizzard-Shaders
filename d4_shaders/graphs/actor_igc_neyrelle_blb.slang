// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Neyrelle's BLB cinematic programs (`IGC_BLB_1180_FX_..._neyrelle_arm_closeup`,
// `IGC_BLB_1230_FX_opaque_subsurface_pbr_neyrelle`): the IGC effect-R&D maps (flowing,
// swapped for a second set past the scalar frame, detail normals over both sets), with a
// vein-faded noise glow along the frame's band that burns the albedo towards a blue.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// The BLB scalar frame: the scalar map (16) against IGC_ScalarFrame_Neyrelle plus its
/// offset, and against that less a tenth and less 0.12. Two mixes (the edge squared and
/// crossed with the earlier one, the overdrive added when toggled) and two bands.
struct IgcNeyrelleScalar
{
    float mix, mix2, band, bandLate, y;

    static IgcNeyrelleScalar make(IgcFxUvs uv)
    {
        float2 sc = d4Sample(tex16, uv.scalar).xy;
        float frame = mat(IGCScalarFrameNeyrelle), offset = mat(IGCScalarFrameOffsetNeyrelle);
        float past = 1.0 - saturate(sc.x / (frame + offset));
        float pastEarly = 1.0 - saturate(sc.x / saturate((offset - 0.100000001) + frame));
        float pastLate = 1.0 - saturate(sc.x / ((offset - 0.119999997) + frame));
        float edge = saturate(exp2(log2(past) * 0.800000012) * 2.0);
        float edgeEarly = saturate(exp2(log2(pastEarly) * 0.800000012) * 2.0);
        float near = saturate(saturate(past) * 3.33333325);
        float nearLate = saturate(saturate(pastLate) * 2.0);
        float over = saturate((mat(IGCScalarFrameOverDriveNeyrelle) * 2.0 - 1.0) + d4Sample(tex99, uv.overdrive).x);
        bool overdrive = mat(IGCScalarFrameOverDriveToggle) > 0.5;
        IgcNeyrelleScalar s;
        s.mix = saturate(overdrive ? over + edge * edge : edge * edge);
        s.mix2 = saturate(overdrive ? over + edge * edgeEarly : edge * edgeEarly);
        s.band = saturate((1.0 - near) * near);
        s.bandLate = saturate((1.0 - nearLate) * nearLate);
        s.y = sc.y;
        return s;
    }
};

/// The glow: a noise (98) and its sixth power under the vein map (122) faded to the
/// fourth, along the band; the passive glow is the vein at a power of its own.
struct IgcNeyrelleVeinGlow
{
    float noise6, fade, edge, banded, burn, darken, passive, blue;

    static IgcNeyrelleVeinGlow make(IgcFxUvs uv, float2 uvNoise, IgcNeyrelleScalar sc)
    {
        float vein = d4Sample(tex122, uv.vein).x;
        float noise = log2(d4Sample(tex98, uvNoise).x);
        IgcNeyrelleVeinGlow v;
        v.fade = saturate(exp2(log2(1.0 - vein) * 4.0));
        v.noise6 = exp2(noise * 6.0);
        v.edge = saturate(v.fade * exp2(noise));
        v.banded = sc.band * sc.y;
        v.burn = saturate(v.edge * 2.0) * v.banded;
        v.darken = saturate((sc.y * 3.0) * sc.bandLate) * saturate(saturate(v.noise6 - v.fade * 22.0) * 3.0);
        v.passive = saturate(exp2(log2(1.0 - vein) * mat(IGCNeyrelleEmissivePassivePower)));
        v.blue = saturate(sc.mix2 * 3.0) * v.passive;
        return v;
    }

    /// The albedo burnt (its z lifted by @p liftZ), darkened, then lerped to the blue.
    float3 tint(float3 c, float liftZ)
    {
        float3 c1 = float3(c.x - burn * c.x, c.y - burn * c.y, liftZ + c.z);
        float3 c2 = c1 - darken * c1;
        return lerp(c2, float3(0.0545919985, 0.284451991, 1.0), blue);
    }

    /// What the tangent normal's tilt is scaled by.
    float normalScale(float mix) { return (((edge * (banded * 555.0 - 1.0) + 1.0) * mix) - 1.0) * edge + 1.0; }
};

/// The two detailed normals lerped (@p d1 over @p d2), z less one.
float3 igcNeyrelleNormalTilt(float3 d2, float3 d1, float k)
{
    return float3((d1.x - d2.x) * k + d2.x, (d1.y - d2.y) * k + d2.y, (d2.z - 1.0) + (d1.z - d2.z) * k);
}

/// The detail roughness by the mask's channels, each map offset.
float igcNeyrelleMaskRoughness(IgcFxDetailUvs du, float3 m)
{
    float r1 = (d4Sample(tex218, du.set1).x * 2.0 - 1.0) * mat(RoughnessIntensityDetailMap1) + mat(RoughnessOffsetDetailMap1);
    float r2 = (d4Sample(tex219, du.set2).x * 2.0 - 1.0) * mat(RoughnessIntensityDetailMap2) + mat(RoughnessOffsetDetailMap2);
    float r3 = (d4Sample(tex220, du.set3).x * 2.0 - 1.0) * mat(RoughnessIntensityDetailMap3) + mat(RoughnessOffsetDetailMap3);
    return (m.x * r1 + m.y * r2) + m.z * r3;
}

/// The detail roughness by the dye mask's sets.
float igcNeyrelleSetRoughness(IgcFxDetailUvs du, float3 d)
{
    return ((d4Sample(tex218, du.set1).x * 2.0 - 1.0) * d.x * mat(RoughnessIntensityDetailMap1) +
            (d4Sample(tex219, du.set2).x * 2.0 - 1.0) * d.y * mat(RoughnessIntensityDetailMap2)) +
           (d4Sample(tex220, du.set3).x * 2.0 - 1.0) * d.z * mat(RoughnessIntensityDetailMap3);
}

/// The first set's normal, flowing when toggled.
float3 igcNeyrelleBaseNormal(IgcFxFlow f, float2 uv)
{
    float3 nFlow = lerp(igcFxUnpack(d4Sample(normal, f.offA + uv)), igcFxUnpack(d4Sample(normal, f.offB + uv)), f.w);
    return mat(FunctionIGCToggleFlowNormal) > 0.5 ? nFlow : igcFxUnpack(d4Sample(normal, uv));
}

/// The albedo of both sets, the first flowing when toggled.
float3 igcNeyrelleColor(IgcFxFlow f, IgcFxUvs uv, float mix)
{
    float3 a = d4Sample(albedo, f.offA + uv.albedo).xyz, b = d4Sample(albedo, f.offB + uv.albedo).xyz;
    float3 base = mat(FunctionIGCToggleFlowColor) > 0.5 ? lerp(a, b, f.w) : d4Sample(albedo, uv.albedo).xyz;
    return lerp(d4Sample(tex13, uv.albedo2).xyz, base, mix);
}

/// `..._neyrelle_arm_closeup`: no metal, dither or alpha; the detail sets weighted by the
/// mask's channels; a rim light coloured over the albedo; the IGC tint and contrast.
public struct IgcNeyrelleArm : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        IgcFxUvs uv = IgcNeyrelleArmLayout.uvs(i);
        IgcFxDetailUvs du = IgcNeyrelleArmLayout.details(i);
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 t = i.viewTangent();
        IgcNeyrelleScalar sc = IgcNeyrelleScalar.make(uv);
        IgcNeyrelleVeinGlow v = IgcNeyrelleVeinGlow.make(uv, IgcNeyrelleArmLayout.noise(i), sc);
        IgcFxFlow f = IgcFxFlow.make(uv.flow, uv.strength);
        float3 m = d4Sample(tex54, du.dyeMask).xyz;

        float3 color = igcNeyrelleColor(f, uv, sc.mix);
        color = v.tint(color, (color.z * 49.0) * v.burn);
        float3 vd = normalize(-p);
        float rim = exp2(log2(saturate(exp2(log2(1.0 - dot(normalize(vd), normalize(g)))))) * mat(RimlightPower));
        float r = rim * v.banded;
        float3 lit = (mat(RimlightColorAdd).xyz * r + color) + (mat(RimlightColorReplace).xyz - color) * (mat(RimlightColorLerp) * r);

        float rough = mat(FunctionIGCToggleFlowRoughness) > 0.5 ? f.sample(roughness, uv.roughness).x
                                                                : d4Sample(roughness, uv.roughness).x;
        float rough1 = saturate(igcNeyrelleMaskRoughness(du, m) + rough);
        float rough2 = saturate(igcNeyrelleMaskRoughness(du, m) + d4Sample(tex113, uv.roughness2).x);
        float3 n1 = igcFxDetailNormal(igcNeyrelleBaseNormal(f, uv.normal), du, m);
        float3 n2 = igcFxDetailNormal(igcFxUnpack(d4Sample(tex48, uv.normal2)), du, m);
        float3 l = igcNeyrelleNormalTilt(n2, n1, sc.mix + 0.100000001);
        float ns = v.normalScale(sc.mix);
        float occlusion = mat(FunctionIGCToggleFlowAO) > 0.5 ? f.sample(ao, uv.ao).x : d4Sample(ao, uv.ao).x;
        float lift = saturate(exp2(log2(saturate(d4Sample(tex99, uv.overdrive).x + 0.150000006)) * 5.0) * 2.0);
        float glow = (mat(RimlightIntensity) * rim + ((mat(IGCEmissiveAnimMult) * 200.0) * saturate(v.noise6 * v.fade)) * lift) *
                         v.banded +
                     (mat(IGCNeyrelleEmissivePassiveMult) * v.passive) * saturate(sc.mix2);

        D4ActorSurface s;
        s.albedo = mat(IGCColorTint).xyz * saturate(lit);
        s.roughness = mat(IGCRoughnessIntensity) *
                      saturate(mat(IGCRoughnessContrast) * ((rough2 - 0.5) + (rough1 - rough2) * sc.mix) + 0.5);
        s.metal = 0.0;
        s.ao = saturate(lerp(d4Sample(tex121, uv.ao2).x, occlusion, sc.mix) * mat(AOMultiplier));
        s.viewNormal = mul(float3((l.x * ns) * mat(IGCOverallNormalIntensity), (l.y * ns) * mat(IGCOverallNormalIntensity),
                                  (l.z * ns) * mat(IGCOverallNormalIntensity) + 1.0),
                           float3x3(t.xyz, cross(g, t.xyz) * t.w, g));
        s.emission = glow / d4Exposure(tex151, exposureSampler);
        s.visible = true;
        s.alpha = 1.0;
        return s;
    }
};

/// `IGC_BLB_1230_FX_opaque_subsurface_pbr_neyrelle`: no metal; the dye mask's detail sets;
/// vertex colour, wetness, the death darkening and the highlight; an opacity map.
public struct IgcNeyrelleBlbSubsurface : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        IgcFxUvs uv = IgcNeyrelleBlbSubsurfaceLayout.uvs(i);
        IgcFxDetailUvs du = IgcNeyrelleBlbSubsurfaceLayout.details(i);
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 t = i.viewTangent();
        IgcNeyrelleScalar sc = IgcNeyrelleScalar.make(uv);
        IgcNeyrelleVeinGlow v = IgcNeyrelleVeinGlow.make(uv, IgcNeyrelleBlbSubsurfaceLayout.noise(i), sc);
        IgcFxFlow f = IgcFxFlow.make(uv.flow, uv.strength);
        float3 d = igcDetailSets(d4Sample(tex54, du.dyeMask).x);

        float occlusion = mat(FunctionIGCToggleFlowAO) > 0.5 ? f.sample(ao, uv.ao).x : d4Sample(ao, uv.ao).x;
        occlusion = lerp(d4Sample(tex121, uv.ao2).x, occlusion, sc.mix);
        float3 color = igcNeyrelleColor(f, uv, sc.mix);
        color = v.tint(color, (v.burn * 49.0) * color.z);
        float wet = saturate(d4ActorSurfaceState().x + mat(WetnessBias));
        if (mat(UseVertexColor) > 0.5)
            color = (mat(VertexColorInfluence) * (i.color0().xyz - 1.0) + 1.0) * color;
        color = color * (1.0 - wet * 0.389999986);

        float rough = mat(FunctionIGCToggleFlowRoughness) > 0.5 ? f.sample(roughness, uv.roughness).x
                                                                : d4Sample(roughness, uv.roughness).x;
        float rough1 = saturate(igcNeyrelleSetRoughness(du, d) + rough);
        float rough2 = saturate(igcNeyrelleSetRoughness(du, d) + d4Sample(tex113, uv.roughness2).x);
        float3 n1 = igcFxDetailNormal(igcNeyrelleBaseNormal(f, uv.normal), du, d);
        float3 n2 = igcFxDetailNormal(igcFxUnpack(d4Sample(tex48, uv.normal2)), du, d);
        float3 l = igcNeyrelleNormalTilt(n2, n1, sc.mix + 0.100000001);
        float ns = v.normalScale(sc.mix);

        float dying = saturate(d4AppearanceAge() / mat(DeathDarkenDuration));
        float death = saturate(dying * dying * (3.0 - dying * 2.0)) * (1.0 - floor(saturate(gActor[59].x * 10000.0)));
        float3 vd = normalize(-p);
        float3 highlight = d4HighlightColor() * exp2(log2(1.0 - dot(normalize(vd), normalize(g))) * mat(ChrHighlightFresnelPower));
        float lift = saturate(exp2(log2(saturate(d4Sample(tex99, uv.overdrive).x + 0.150000006)) * 5.0) * 2.0);
        float glow = (((v.banded * 200.0) * mat(IGCEmissiveAnimMult)) * saturate(v.noise6 * v.fade)) * lift +
                     (mat(IGCNeyrelleEmissivePassiveMult) * v.passive) * saturate(sc.mix2);

        D4ActorSurface s;
        s.albedo = mad(0.25, highlight, lerp(color, mat(DeathDarkenMultiplier) * color, death));
        s.roughness = lerp(rough2, rough1, sc.mix) * (1.0 - wet * 0.360000014);
        s.metal = 0.0;
        s.ao = mat(AOMultiplier) * occlusion;
        s.viewNormal = mul(float3(l.x * ns, l.y * ns, l.z * ns + 1.0), float3x3(t.xyz, cross(g, t.xyz) * t.w, g));
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul), glow) / d4Exposure(tex151, exposureSampler);
        s.visible = i.color1().x >= d4DitherThreshold(i.position().xy);
        s.alpha = d4Sample(tex108, IgcNeyrelleBlbSubsurfaceLayout.opacity(i)).x;
        return s;
    }
};

/// Their translucency: the colour map (11) at a strength from the thickness maps of the
/// two sets, mixed by the scalar frame.
public struct IgcNeyrelleBlbTranslucency<L : IIgcFxLayout> : IActorTranslucency
{
    public static float3 color(D4Interpolants i)
    {
        IgcFxUvs uv = L.uvs(i);
        float thickness = lerp(d4Sample(tex104, uv.translucency2).x, d4Sample(tex118, uv.translucency).x,
                               IgcNeyrelleScalar.make(uv).mix);
        float t = saturate(max(mat(TranslucencyIntensity) * thickness, mat(TranslucencyMinimumBrightness)));
        return d4Sample(tex11, uv.translucencyColor).xyz * t;
    }
    public static bool on(D4Interpolants i) { return d4Sample(tex145, L.uvs(i).subsurface).x > 0.5; }
};

/// `..._neyrelle_arm_closeup`'s TEXCOORDs.
public struct IgcNeyrelleArmLayout : IIgcFxDetailLayout
{
    public static IgcFxUvs uvs(D4Interpolants i)
    {
        float4 tc8 = i.texcoord8(), tc9 = i.texcoord9(), tc10 = i.texcoord10(), tc11 = i.texcoord11(),
               tc12 = i.texcoord12(), tc13 = i.texcoord13(), tc15 = i.texcoord15(), tc16 = i.texcoord16(),
               tc17 = i.texcoord17(), tc18 = i.texcoord18();
        IgcFxUvs u;
        u.scalar = tc8.xy;
        u.overdrive = tc9.zw;
        u.flow = tc16.zw;
        u.strength = tc10.zw;
        u.ao = tc12.zw;
        u.ao2 = tc17.xy;
        u.albedo = tc8.xy;
        u.albedo2 = tc11.zw;
        u.vein = tc17.zw;
        u.normal = tc9.xy;
        u.normal2 = tc12.xy;
        u.roughness = tc18.xy;
        u.roughness2 = tc13.xy;
        u.translucency = tc15.xy;
        u.translucency2 = tc10.xy;
        u.translucencyColor = tc11.xy;
        u.subsurface = tc13.zw;
        u.metal = u.emissive = u.emissive2 = float2(0.0, 0.0);
        return u;
    }
    public static IgcFxDetailUvs details(D4Interpolants i)
    {
        float4 tc14 = i.texcoord14();
        IgcFxDetailUvs u;
        u.set1 = tc14.xy;
        u.set2 = tc14.zw;
        u.set3 = i.texcoord16().xy;
        u.dyeMask = i.texcoord15().zw;
        return u;
    }
    public static float2 noise(D4Interpolants i) { return i.texcoord8().zw; }
    public static float alpha(float4 a, float4 b, float4 m, float w) { return 1.0; }
};

/// `IGC_BLB_1230_FX_opaque_subsurface_pbr_neyrelle`'s TEXCOORDs.
public struct IgcNeyrelleBlbSubsurfaceLayout : IIgcFxDetailLayout
{
    public static IgcFxUvs uvs(D4Interpolants i)
    {
        float4 tc11 = i.texcoord11(), tc12 = i.texcoord12(), tc13 = i.texcoord13(), tc14 = i.texcoord14(),
               tc15 = i.texcoord15(), tc16 = i.texcoord16(), tc17 = i.texcoord17(), tc19 = i.texcoord19(),
               tc20 = i.texcoord20(), tc21 = i.texcoord21();
        IgcFxUvs u;
        u.scalar = tc11.xy;
        u.overdrive = tc12.zw;
        u.flow = tc20.xy;
        u.strength = tc13.zw;
        u.ao = tc16.xy;
        u.ao2 = tc20.zw;
        u.albedo = tc11.xy;
        u.albedo2 = tc15.xy;
        u.vein = tc21.xy;
        u.normal = tc12.xy;
        u.normal2 = tc15.zw;
        u.roughness = tc21.zw;
        u.roughness2 = tc16.zw;
        u.translucency = tc19.zw;
        u.translucency2 = tc13.xy;
        u.translucencyColor = tc14.xy;
        u.subsurface = tc17.xy;
        u.metal = u.emissive = u.emissive2 = float2(0.0, 0.0);
        return u;
    }
    public static IgcFxDetailUvs details(D4Interpolants i)
    {
        float4 tc17 = i.texcoord17(), tc18 = i.texcoord18();
        IgcFxDetailUvs u;
        u.set1 = tc17.zw;
        u.set2 = tc18.xy;
        u.set3 = tc18.zw;
        u.dyeMask = i.texcoord19().xy;
        return u;
    }
    public static float2 noise(D4Interpolants i) { return i.texcoord11().zw; }
    public static float2 opacity(D4Interpolants i) { return i.texcoord14().zw; }
    public static float alpha(float4 a, float4 b, float4 m, float w) { return 1.0; }
};
