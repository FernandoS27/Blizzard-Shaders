// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `hero_human_LiquidFill`: the prop's liquid (graphs/actor_liquid_fill.slang) on a
// hero, its fill level in TEXCOORD11. A hero's surface laid over it: the wetness, the
// highlight fresnel, the rim glow on the twice-turned normal and the override colour;
// a druid's form may dissolve it.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// What the hero's dissolve makes of the liquid's alpha.
public interface IHeroLiquidDissolve
{
    static float alpha(float alpha, D4Interpolants i);
}

public struct HeroLiquidDissolveOff : IHeroLiquidDissolve
{
    public static float alpha(float alpha, D4Interpolants i) { return alpha; }
};

/// The druid's form, as HeroDissolveDruid lays it, from its ramp (texture 159, on the
/// swipe's sampler) and noise (160).
public struct HeroLiquidDissolveDruid : IHeroLiquidDissolve
{
    public static float alpha(float alpha, D4Interpolants i)
    {
        float form = 0.0;
        if (mat(OverrideDruidForm) == 0.0)
        {
            float4 d = d4ActorDissolve();
            float2 uv = float2(d4BoundsAngle(i.texcoord7()), (1.5 - d4BoundsAt(i.texcoord7(), 2)) - d.y * 1.5);
            float4 ramp = d4SampleWith(tex159, swipeSampler, uv);
            float noise = d4Sample(tex160, float2(i.texcoord8().x * 4.0, i.texcoord8().y * 0.5)).x;
            form = saturate(floor(ramp.y * 2.0 * (d.x == 0.0 ? 1.0 - ramp.x : ramp.x) - 1.0 + noise));
        }
        else if (mat(OverrideDruidForm) == 1.0)
        {
            form = 1.0;
        }
        float a = saturate(form * alpha);
        d4Clip(a - 0.25);
        return a;
    }
};

public struct HeroLiquidFill<D : IHeroLiquidDissolve> : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 t = i.viewTangent();
        float4 obj = i.texcoord7();
        float3 world = mul(d4InverseView(), float4(p, 1.0)).xyz;

        float2 uvCylinder = liquidCylinderUv(liquidAxes(obj.xyz), liquidAxes(d4BoundsMin().xyz),
                                             liquidAxes(d4BoundsMax().xyz));
        float2 uv = mat(UseTextureUV) > 0.5 ? i.texcoord8().xy : uvCylinder;
        float2 nxy = d4Sample(tex48, uv).xy * 2.0 - 1.0;
        float nz = sqrt(max(1.0 - nxy.x * nxy.x - nxy.y * nxy.y, 0.0));

        float flow = mat(LiquidSurfaceSpeed) * d4Time();
        float freq = mat(LiquidFillSurfaceSmoothnessFreq);
        float ripple = d4Sample(worldDye, float2(freq * obj.x + flow, freq * obj.z + flow)).x;
        float wave = sin(d4Time() * mat(LiquidWaveSpeed) + mat(LiquidWaveFrequency) * world.x);
        float3 v = normalize(-p);
        float3 bitangent = cross(g, t.xyz) * t.w;
        float3x3 tbn = float3x3(t.xyz, bitangent, g);
        float3 n = mul(float3(nxy, nz), tbn);
        float facing = dot(n, v);
        float parallax = facing * mat(LiquidParallax);
        float level = (world.z + wave * mat(LiquidWaveHeightMovement)) + ripple * 0.00999999978 * mat(LiquidHeightSmoothness);
        float depth = (pow(abs(obj.x), 1.39999998) * mat(LiquidFillConcaveFactor) + i.texcoord11().x) - level;

        float2 scaled = mat(LiquidTextureScale) * uv;
        float2 bubbleUv = mat(LiquidBubbleSize) * scaled;
        float drift = mat(LiquidInternalMovement) * depth;
        float near = parallax * 2.0, far = parallax * 0.300000012;
        float a = d4Sample(tex43, float2(scaled.x + near, (scaled.y + near) + drift)).x;
        float b = d4Sample(tex43, float2(scaled.x + far, (scaled.y + far) + drift * 1.29999995)).x;
        float scatter = pow(max(1.0 - depth / mat(LiquidFillSurfaceScatteringFactor), 0.0), mat(LiquidFillScatteringFade)) *
                        mat(LiquidFillScatteringIntensity);
        float edge = pow(max(1.0 - depth * 200.0, 0.0), 1.0) * 2.0;
        float sun = max(pow(0.5 - max(dot(n, d4SunDirection()), 0.0), 3.0) * 0.400000006, 0.0);
        float2 sparkleUv = float2(bubbleUv.x + level, (d4Time() * 0.00999999978 + level) + bubbleUv.y);
        float3 sparkle = clamp(tex45.SampleBias(bubbleSampler, sparkleUv, gStatic[107].w - 2.0).xyz, 0.0, 1.0) * 5.0;
        float variation = lerp(1.0 / mat(LiquidColorVariation), mat(LiquidColorVariation) + 16.0, b * a);
        float3 liquid = saturate(mat(LiquidColor).xyz * (sparkle + variation));

        float above = clamp(ceil(dot(g, v) + 0.0500000007), 0.0, 1.0);
        float fresnel = pow(max(facing, 0.0), mat(LiquidFresnel)) * mat(LiquidFresnelIntensity);
        float3 surface = mat(LiquidSurfaceColor).xyz * 2.0 * (clamp(scatter, 0.0, 1.0) * 0.699999988 + 0.300000012);
        float3 under = surface * surface;
        float3 top = mat(LiquidSurfaceColor).xyz * (edge + scatter);
        float glowMul = d4SunStrength() > mat(LightIntensityThreshold) ? mat(EmissiveMultiplierDay) : mat(EmissiveMultiplierNight);
        float3 turned = float3(above * n.x, above * n.y, above * (n.z + 1.0) - 1.0);

        float2 uvDissolve = liquidCylinderUv(obj.xyz, d4BoundsMin().xyz, d4BoundsMax().xyz);
        float dissolve = saturate((mat(CharacterDissolve) * 2.0 - 1.0) + saturate(d4SampleWith(tex46, dissolveSampler, uvDissolve).x));
        float swipe = saturate(d4SampleWith(tex94, swipeSampler, uvDissolve).x + mat(CharacterDissolveSwipe));

        // The hero's layer: the rim glow reads the turned normal taken through the frame again.
        float wet = saturate(d4ActorSurfaceState().x + mat(WetnessBias));
        float3 highlight = d4HighlightColor() * exp2(log2(1.0 - dot(normalize(v), normalize(g))) * mat(ChrHighlightFresnelPower));
        float rim = d4ActorRimGlow(normalize(mul(turned, tbn)), d4BoundsHeight(obj));
        float4 over = d4ActorOverrideColor();
        float3 color = (1.0 - wet * 0.649999976) * (((top - under) + liquid) * above + under);

        D4ActorSurface s;
        s.albedo = lerp(mad(0.25, highlight, color), over.xyz, over.w * rim);
        s.roughness = 0.0;
        s.metal = 0.0;
        s.ao = 1.0;
        s.viewNormal = turned;
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         glowMul * (((0.300000012 - above * 0.300000012) + fresnel) + sun)) /
                         d4Exposure(tex151, exposureSampler) +
                     rim;
        s.visible = true;
        s.alpha = D.alpha(saturate((swipe * dissolve) * max(float(sign(depth)), 0.0)), i);
        return s;
    }
};
