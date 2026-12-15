// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The hollow's tendrils (`vfx_actor_hollow_tendrils_multiRibbons`, P31): the goop rope's
// tube (vfx_goop.slang) on an actor's ribbons. Each ribbon's length and detail offset ride
// TEXCOORD9, its reveal the actor's values; the colour takes the uber graph's recolour,
// the emission the actor's glow, and the coverage the remote player's dither. The tube is
// spelled again here, its float order the same.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

public struct VfxHollowTendrils : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float2 uv = i.texcoord7().xy;
        float len = i.texcoord9().x;
        float vc = uv.y * 2.0 - 1.0;
        bool flip = mat(FlipV) > 0.5;
        float vf = flip ? 1.0 - uv.y : uv.y;
        bool mirror = mat(ShapeMirror) > 0.5;
        float vm = mirror ? (flip ? 1.0 - abs(vc) : abs(vc)) : vf;
        float tip = 1.0 - vm;
        float logTip = log2(tip);

        float2 d = d4Sample(tex105, float2(mat(ShapeDistortionXScale) * uv.x,
                                           d4Time() * mat(ShapeDistortionSpeed) +
                                               (vf * len) * mat(ShapeDistortionYScale))).xy;
        float wobble = ((1.0 - saturate(exp2(logTip * mat(ShapeDissolveTipPower)))) * mat(ShapeDistortionAmount)) *
                       exp2(logTip * mat(ShapeDissolvePower));
        float side = mirror ? float(sign(vc)) : 1.0;
        float offX = (mad(d.x, 2.0, -1.0) * wobble) * side;
        float offY = (mad(d.y, 2.0, -1.0) * wobble) * side;

        float centre = max(mat(ShapeDistortionAmount), 1.0) * (uv.y - 0.5);
        float reveal = saturate((saturate(ceil(d4ActorVfxValues().y * 2.0) - 1.0) + -1.0) +
                                (mat(SahpeInverseReveal) > 0.5 ? 1.0 : 0.0));
        float x = ((mat(ShapeVOffset) + 0.5) + offY) + (flip ? -centre : centre);
        float sv = saturate(((x * -2.0 + 1.0) * reveal + x) / i.texcoord3().x);
        float ld = len * i.texcoord3().x;
        float sx = ((uv.x - 0.5) + offX) * 2.0;
        float ld2 = ld * 2.0;
        float sy = saturate(1.0 - ld2 * sv) - saturate(1.0 - saturate(ld2 * (1.0 - sv)));
        float radius = sqrt(sx * sx + sy * sy);
        float angle = saturate(atan2(sy, sx) * 0.159154937 + 0.5);

        float along = saturate(ceil(sx)) * 0.5 + sv * 2.0;
        float sides = exp2(log2(sin(abs((angle + -0.5) * 2.0) * 3.14159274)) * 5.0);
        bool taperInverse = mat(ShapeTaperInverse) > 0.5;
        float taper = taperInverse ? vm : tip;
        float scroll = -(d4Time() * mat(ShapeDeformBaseSpeed));
        float3 noise = d4SampleWith(tex97, vfxNoiseSampler,
                                    float2((taperInverse ? -1.0 : 1.0) * scroll + along * mat(ShapeDeformScale),
                                           frac(scroll))).xyz;
        float minDeform = saturate((taper * taper) * 5.0 + mat(ShapeMinDeform));
        float size = mat(ShapeSizeThreshold) * saturate(exp2(log2(taper) * mat(ShapeTaperPower)) + mat(ShapeMinThreshold));
        float nx = (0.5 - noise.x) * sides + noise.x;
        float nz = (0.5 - noise.z) * sides + noise.z;
        float deform = (mat(ShapeDeform) * minDeform) * (1.0 - size);
        float edge = deform * nx + size;
        float rim = exp2(log2(1.0 - radius / edge));
        float rimSat = saturate(rim);
        float inside = radius > edge ? 0.0 : 1.0;

        float ny = (-noise.y - (0.5 - noise.y) * sides) + nx;
        float mid = ((nz - nx) - ny) * 0.5 + ny;
        float slope = (0.0245436933 / mat(ShapeDeformScale)) * ((ld + -1.0) * 1.27323949 + 1.0);
        float3 t = normalize(float3(slope, mid * deform, 0.0));
        float3 u = normalize(float3(-t.y, t.x, 0.0));
        float a = rimSat * -1.57079637, b = (angle + 0.25) * -6.28318548;
        float p1 = mad(u.y, cos(a), 0.0), p2 = mad(u.y, -sin(a), 0.0);
        float q1 = mad(p1, sin(b), cos(b) * u.x), q2 = mad(p1, cos(b), -(u.x * sin(b)));
        float3 fa = normalize(float3(0.0, p2, -q2));
        float3 fb = float3(fa.y * p2 - fa.z * q2, fa.z * q1, -(q1 * fa.y));
        float rb = rsqrt(dot(fb, fb));

        // The detail's UV adds the ribbon's offset (TEXCOORD9.yz) to the wobble.
        float squash = (1.0 - mat(SurfaceElasticity)) * (1.0 - edge) + edge;
        float2 detailUv = float2(((offX + i.texcoord9().y) + mat(DetailSurfaceScale) * ((uv.x - 0.5) / squash)) +
                                     d4Time() * mat(DetailSurfaceSpeedX),
                                 ((offY + i.texcoord9().z) + (uv.y * len) * mat(DetailSurfaceScale)) +
                                     d4Time() * mat(DetailSurfaceSpeedY));
        float up = saturate(exp2(log2(1.0 - rimSat) * 3.0) + mat(DetailNormalUPContribution));
        float3 dn = d4UnpackNormal(d4Sample(tex47, detailUv).xy);
        float3 nd = normalize(float3((1.0 - up) * dn.x, (1.0 - up) * dn.y, up + dn.z));
        float3 nt = float3(mad(nd.z, q1, (rb * nd.x) * fb.x), mad(nd.z, q2, mad(nd.y, fa.y, (rb * nd.x) * fb.y)),
                           mad(nd.z, p2, mad(nd.y, fa.z, (nd.x * fb.z) * rb)));

        float lengthMask = saturate((tip * len) * (1.0 - mat(EmissiveLength)));
        float depth = mat(ShapeDepth) + lengthMask * mat(ShapeDepthAlongLenght);
        float4 tg = i.viewTangent();
        float3 bitangent = cross(i.viewNormal(), tg.xyz) * tg.w;
        float3 nv = mul(nt, float3x3(tg.xyz, bitangent, i.viewNormal()));
        float facing = dot(nv, mul((float3x3)d4View(), normalize(-i.viewPosition())));
        float deep = exp2(log2(1.0 - d4Sample(tex108, detailUv).x) * depth) * depth;
        float cube = exp2(log2(d4Sample(tex99, detailUv).x) * 3.0) * 10.0;
        float edgeGlow = mat(FresnelOverLenght) > 0.5 ? cube * (1.0 - lengthMask) : cube;
        float fresnel = ((mat(FresnelStrength) * exp2(log2(abs(facing)) * mat(FresnelPower))) *
                         exp2(log2(1.0 - saturate(deep)) * 5.0)) *
                        saturate(edgeGlow);
        float body = saturate(exp2(log2(rim) * (lengthMask * 1.5 + 0.5)) * deep) * (1.0 - lengthMask);

        float3 color = (mat(Color2).xyz - mat(Color).xyz) * body + mat(Color).xyz;
        color = (mat(FresnelColor).xyz - color) * fresnel + color;
        color = mat(UseVertexColor) > 0.5 ? color * i.color0().xyz : color;
        float3 recolored = vfxRecolor<VfxActorSkinned>(color * mat(ColorGlobalTint).xyz);

        float glow = (d4ActorVfxValues().x * body + fresnel) * mat(EmissiveMultiplier);
        float emission = mat(ExposureCompensationEnabled) > 0.5 ? glow / d4Exposure(tex151, exposureSampler) : glow;
        float alpha = saturate((mat(DruidHumanFormAlpha) * inside) * mat(AlphaBrightnessGlobal)) * i.color1().x;
        alpha = (alpha < mat(AlphaTestThreshold) ? 0.0 : 1.0) * alpha;
        float faded = mat(RemotePlayerAlphaFadeValue) >= d4DitherThreshold(i.position().xy) ? 1.0 : 0.0;

        D4Surface s;
        s.albedo = vfxHostileTint(recolored);
        s.roughness = 0.0;
        s.metal = 0.0;
        s.ao = 1.0;
        s.normal = nt;
        s.emission = emission * mat(RemotePlayerAlphaFadeValue);
        s.coverage = 1.0;
        s.alpha = alpha * faded;
        return s;
    }
};
