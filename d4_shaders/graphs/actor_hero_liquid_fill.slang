// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `hero_human_LiquidFill`: the prop's liquid (graphs/actor_liquid_fill.slang) on a
// hero, its fill level in TEXCOORD11. A hero's surface laid over it: the wetness, the
// highlight fresnel, the rim glow on the twice-turned normal and the override colour;
// a druid's form may dissolve it.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

/// What the hero's dissolve makes of the liquid's alpha.
public interface IHeroLiquidDissolve
{
    static float alpha(float alpha, Interpolants i);
}

public struct HeroLiquidDissolveOff : IHeroLiquidDissolve
{
    public static float alpha(float alpha, Interpolants i) { return alpha; }
};

/// The druid's form, as HeroDissolveDruid lays it, from its ramp (texture 159, on the
/// swipe's sampler) and noise (160).
public struct HeroLiquidDissolveDruid : IHeroLiquidDissolve
{
    public static float alpha(float alpha, Interpolants i)
    {
        float form = 0.0;
        if (mat(OverrideDruidForm) == DruidForm.Shapeshift)
        {
            float4 d = actor::dissolve();
            float2 uv = float2(actor::boundsAngle(i.texcoord7()), (1.5 - actor::boundsAt(i.texcoord7(), 2)) - d.y * 1.5);
            float4 ramp = sampleMapWith(tex159, swipeSampler, uv);
            float noise = sampleMap(tex160, float2(i.texcoord8().x * 4.0, i.texcoord8().y * 0.5)).x;
            form = saturate(floor(ramp.y * 2.0 * (d.x == 0.0 ? 1.0 - ramp.x : ramp.x) - 1.0 + noise));
        }
        else if (mat(OverrideDruidForm) == DruidForm.Shown)
        {
            form = 1.0;
        }
        float a = saturate(form * alpha);
        portableClip(a - kAlphaCutoff);
        return a;
    }
};

public struct HeroLiquidFill<D : IHeroLiquidDissolve> : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 objectPos = i.texcoord7();
        float3 world = mul(scene::inverseView(), float4(viewPos, 1.0)).xyz;

        float2 uvCylinder = liquidCylinderUv(liquidAxes(objectPos.xyz), liquidAxes(actor::boundsMin().xyz),
                                             liquidAxes(actor::boundsMax().xyz));
        float2 uv = mat(UseTextureUV) > 0.5 ? i.texcoord8().xy : uvCylinder;

        float flow = mat(LiquidSurfaceSpeed) * scene::time();
        float freq = mat(LiquidFillSurfaceSmoothnessFreq);
        float ripple = sampleMap(worldDye, float2(freq * objectPos.x + flow, freq * objectPos.z + flow)).x;
        float wave = sin(scene::time() * mat(LiquidWaveSpeed) + mat(LiquidWaveFrequency) * world.x);
        float3 viewVec = normalize(-viewPos);
        float3x3 tbn = i.tangentFrame();
        float3 n = mul(unpackNormal(sampleMap(tex48, uv).xy), tbn);
        float facing = dot(n, viewVec);
        float parallax = facing * mat(LiquidParallax);
        float level = (world.z + wave * mat(LiquidWaveHeightMovement)) + ripple * 0.00999999978 * mat(LiquidHeightSmoothness);
        float depth = (pow(abs(objectPos.x), 1.39999998) * mat(LiquidFillConcaveFactor) + i.texcoord11().x) - level;

        float2 scaled = mat(LiquidTextureScale) * uv;
        float2 bubbleUv = mat(LiquidBubbleSize) * scaled;
        float drift = mat(LiquidInternalMovement) * depth;
        float near = parallax * 2.0, far = parallax * 0.300000012;
        float a = sampleMap(tex43, float2(scaled.x + near, (scaled.y + near) + drift)).x;
        float b = sampleMap(tex43, float2(scaled.x + far, (scaled.y + far) + drift * 1.29999995)).x;
        float scatter = pow(max(1.0 - depth / mat(LiquidFillSurfaceScatteringFactor), 0.0), mat(LiquidFillScatteringFade)) *
                        mat(LiquidFillScatteringIntensity);
        float edge = pow(max(1.0 - depth * 200.0, 0.0), 1.0) * 2.0;
        float sun = max(pow(0.5 - max(dot(n, scene::sunDirection()), 0.0), 3.0) * 0.400000006, 0.0);
        float2 sparkleUv = float2(bubbleUv.x + level, (scene::time() * 0.00999999978 + level) + bubbleUv.y);
        float3 sparkle = clamp(tex45.SampleBias(bubbleSampler, sparkleUv, gStatic[107].w - 2.0).xyz, 0.0, 1.0) * 5.0;
        float variation = lerp(1.0 / mat(LiquidColorVariation), mat(LiquidColorVariation) + 16.0, b * a);
        float3 liquid = saturate(mat(LiquidColor).xyz * (sparkle + variation));

        float above = clamp(ceil(dot(geomNormal, viewVec) + 0.0500000007), 0.0, 1.0);
        float fresnel = pow(max(facing, 0.0), mat(LiquidFresnel)) * mat(LiquidFresnelIntensity);
        float3 surface = mat(LiquidSurfaceColor).xyz * 2.0 * (clamp(scatter, 0.0, 1.0) * 0.699999988 + 0.300000012);
        float3 under = surface * surface;
        float3 top = mat(LiquidSurfaceColor).xyz * (edge + scatter);
        float glowMul = scene::sunStrength() > mat(LightIntensityThreshold) ? mat(EmissiveMultiplierDay) : mat(EmissiveMultiplierNight);
        float3 turned = float3(above * n.x, above * n.y, above * (n.z + 1.0) - 1.0);

        float2 uvDissolve = liquidCylinderUv(objectPos.xyz, actor::boundsMin().xyz, actor::boundsMax().xyz);
        float dissolve = saturate((mat(CharacterDissolve) * 2.0 - 1.0) + saturate(sampleMapWith(tex46, dissolveSampler, uvDissolve).x));
        float swipe = saturate(sampleMapWith(tex94, swipeSampler, uvDissolve).x + mat(CharacterDissolveSwipe));

        // The hero's layer: the rim glow reads the turned normal taken through the frame again.
        float wet = actor::wetness();
        float3 highlight = actor::highlight(dot(normalize(viewVec), normalize(geomNormal)));
        float rim = actor::rimGlow(normalize(mul(turned, tbn)), actor::boundsHeight(objectPos));
        float4 over = actor::overrideColor();
        float3 color = (1.0 - wet * 0.649999976) * (((top - under) + liquid) * above + under);

        actor::Surface s;
        s.albedo = lerp(actor::highlighted(color, highlight), over.xyz, over.w * rim);
        s.roughness = 0.0;
        s.metal = 0.0;
        s.ao = 1.0;
        s.viewNormal = turned;
        s.emission = mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         glowMul * (((0.300000012 - above * 0.300000012) + fresnel) + sun)) /
                         readExposure(tex151, exposureSampler) +
                     rim;
        s.visible = true;
        s.alpha = D.alpha(saturate((swipe * dissolve) * max(float(sign(depth)), 0.0)), i);
        return s;
    }
};
