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
using namespace diablo4;

#define mat(name) D4_MAT_##name

public struct VfxHollowTendrils : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float2 uv = i.texcoord7().xy;
        float len = i.texcoord9().x;
        float vCentred = uv.y * 2.0 - 1.0;
        bool flip = mat(FlipV) > 0.5;
        float vFlipped = flip ? 1.0 - uv.y : uv.y;
        bool mirror = mat(ShapeMirror) > 0.5;
        float vMirrored = mirror ? (flip ? 1.0 - abs(vCentred) : abs(vCentred)) : vFlipped;
        float tip = 1.0 - vMirrored;
        float logTip = log2(tip);

        float2 distortion = sampleMap(tex105, float2(mat(ShapeDistortionXScale) * uv.x,
                                                    scene::time() * mat(ShapeDistortionSpeed) +
                                                        (vFlipped * len) * mat(ShapeDistortionYScale))).xy;
        float wobble = ((1.0 - saturate(exp2(logTip * mat(ShapeDissolveTipPower)))) * mat(ShapeDistortionAmount)) *
                       exp2(logTip * mat(ShapeDissolvePower));
        float side = mirror ? float(sign(vCentred)) : 1.0;
        float offX = (mad(distortion.x, 2.0, -1.0) * wobble) * side;
        float offY = (mad(distortion.y, 2.0, -1.0) * wobble) * side;

        float centre = max(mat(ShapeDistortionAmount), 1.0) * (uv.y - 0.5);
        float reveal = saturate((saturate(ceil(actor::vfxValues().y * 2.0) - 1.0) + -1.0) +
                                (mat(SahpeInverseReveal) > 0.5 ? 1.0 : 0.0));
        float x = ((mat(ShapeVOffset) + 0.5) + offY) + (flip ? -centre : centre);
        float tubeV = saturate(invertBy(x, reveal) / i.texcoord3().x);
        float tubeLen = len * i.texcoord3().x;
        float tubeX = ((uv.x - 0.5) + offX) * 2.0;
        float tubeLenX2 = tubeLen * 2.0;
        float tubeY = saturate(1.0 - tubeLenX2 * tubeV) - saturate(1.0 - saturate(tubeLenX2 * (1.0 - tubeV)));
        float radius = sqrt(tubeX * tubeX + tubeY * tubeY);
        float angle = saturate(angleTurns(tubeY, tubeX));

        float along = asSwitch(tubeX) * 0.5 + tubeV * 2.0;
        float sides = powExp2(sin(abs((angle + -0.5) * 2.0) * kPi), 5.0);
        bool taperInverse = mat(ShapeTaperInverse) > 0.5;
        float taper = taperInverse ? vMirrored : tip;
        float scroll = -(scene::time() * mat(ShapeDeformBaseSpeed));
        float3 noise = sampleMapWith(tex97, vfxNoiseSampler,
                                    float2((taperInverse ? -1.0 : 1.0) * scroll + along * mat(ShapeDeformScale),
                                           frac(scroll))).xyz;
        float minDeform = saturate((taper * taper) * 5.0 + mat(ShapeMinDeform));
        float size = mat(ShapeSizeThreshold) * saturate(powExp2(taper, mat(ShapeTaperPower)) + mat(ShapeMinThreshold));
        float noiseX = (0.5 - noise.x) * sides + noise.x;
        float noiseZ = (0.5 - noise.z) * sides + noise.z;
        float deform = (mat(ShapeDeform) * minDeform) * (1.0 - size);
        float edge = deform * noiseX + size;
        float rim = exp2(log2(1.0 - radius / edge));
        float rimSat = saturate(rim);
        float inside = radius > edge ? 0.0 : 1.0;

        float noiseY = (-noise.y - (0.5 - noise.y) * sides) + noiseX;
        float mid = ((noiseZ - noiseX) - noiseY) * 0.5 + noiseY;
        float slope = (0.0245436933 / mat(ShapeDeformScale)) * ((tubeLen + -1.0) * 1.27323949 + 1.0);
        float3 t = normalize(float3(slope, mid * deform, 0.0));
        float3 perp = normalize(float3(-t.y, t.x, 0.0));
        float tiltAngle = rimSat * -kHalfPi, spinAngle = (angle + 0.25) * -kTwoPi;
        float tiltY = mad(perp.y, cos(tiltAngle), 0.0), tiltZ = mad(perp.y, -sin(tiltAngle), 0.0);
        float spinX = mad(tiltY, sin(spinAngle), cos(spinAngle) * perp.x),
              spinY = mad(tiltY, cos(spinAngle), -(perp.x * sin(spinAngle)));
        float3 tangentA = normalize(float3(0.0, tiltZ, -spinY));
        float3 tangentB = float3(tangentA.y * tiltZ - tangentA.z * spinY, tangentA.z * spinX, -(spinX * tangentA.y));
        float invLenB = rsqrt(dot(tangentB, tangentB));

        // The detail's UV adds the ribbon's offset (TEXCOORD9.yz) to the wobble.
        float squash = (1.0 - mat(SurfaceElasticity)) * (1.0 - edge) + edge;
        float2 detailUv = float2(((offX + i.texcoord9().y) + mat(DetailSurfaceScale) * ((uv.x - 0.5) / squash)) +
                                     scene::time() * mat(DetailSurfaceSpeedX),
                                 ((offY + i.texcoord9().z) + (uv.y * len) * mat(DetailSurfaceScale)) +
                                     scene::time() * mat(DetailSurfaceSpeedY));
        float up = saturate(powExp2(1.0 - rimSat, 3.0) + mat(DetailNormalUPContribution));
        float3 detailRaw = unpackNormal(sampleMap(tex47, detailUv).xy);
        float3 detailN = normalize(float3((1.0 - up) * detailRaw.x, (1.0 - up) * detailRaw.y, up + detailRaw.z));
        float3 tubeN = float3(mad(detailN.z, spinX, (invLenB * detailN.x) * tangentB.x),
                              mad(detailN.z, spinY, mad(detailN.y, tangentA.y, (invLenB * detailN.x) * tangentB.y)),
                              mad(detailN.z, tiltZ, mad(detailN.y, tangentA.z, (detailN.x * tangentB.z) * invLenB)));

        float lengthMask = saturate((tip * len) * (1.0 - mat(EmissiveLength)));
        float depth = mat(ShapeDepth) + lengthMask * mat(ShapeDepthAlongLenght);
        float4 viewTan = i.viewTangent();
        float3 bitangent = cross(i.viewNormal(), viewTan.xyz) * viewTan.w;
        float3 viewNormal = mul(tubeN, float3x3(viewTan.xyz, bitangent, i.viewNormal()));
        float facing = dot(viewNormal, mul((float3x3)scene::view(), normalize(-i.viewPosition())));
        float deep = powExp2(1.0 - sampleMap(tex108, detailUv).x, depth) * depth;
        float cube = powExp2(sampleMap(tex99, detailUv).x, 3.0) * 10.0;
        float edgeGlow = mat(FresnelOverLenght) > 0.5 ? cube * (1.0 - lengthMask) : cube;
        float fresnel = ((mat(FresnelStrength) * powExp2(abs(facing), mat(FresnelPower))) *
                         powExp2(1.0 - saturate(deep), 5.0)) *
                        saturate(edgeGlow);
        float body = saturate(powExp2(rim, (lengthMask * 1.5 + 0.5)) * deep) * (1.0 - lengthMask);

        float3 color = (mat(Color2).xyz - mat(Color).xyz) * body + mat(Color).xyz;
        color = (mat(FresnelColor).xyz - color) * fresnel + color;
        color = mat(UseVertexColor) > 0.5 ? color * i.color0().xyz : color;
        float3 recolored = vfxRecolor<VfxActorSkinned>(color * mat(ColorGlobalTint).xyz);

        float glow = (actor::vfxValues().x * body + fresnel) * mat(EmissiveMultiplier);
        float emission = mat(ExposureCompensationEnabled) > 0.5 ? glow / readExposure(tex151, exposureSampler) : glow;
        float alpha = saturate((mat(DruidHumanFormAlpha) * inside) * mat(AlphaBrightnessGlobal)) * i.color1().x;
        alpha = (alpha < mat(AlphaTestThreshold) ? 0.0 : 1.0) * alpha;
        float faded = mat(RemotePlayerAlphaFadeValue) >= ditherThreshold(i.position().xy) ? 1.0 : 0.0;

        Surface s;
        s.albedo = vfxHostileTint(recolored);
        s.roughness = 0.0;
        s.metal = 0.0;
        s.ao = 1.0;
        s.normal = tubeN;
        s.emission = emission * mat(RemotePlayerAlphaFadeValue);
        s.coverage = 1.0;
        s.alpha = alpha * faded;
        return s;
    }
};
