#version 460 core

#include <flutter/runtime_effect.glsl>

uniform vec2 u_size;
uniform float u_radius;
uniform float u_strength;
uniform float u_aberration;

uniform sampler2D u_texture_input;

out vec4 frag_color;

float roundedRectSDF(vec2 p, vec2 halfSize, float radius) {
  vec2 q = abs(p) - halfSize + vec2(radius);
  return min(max(q.x, q.y), 0.0) + length(max(q, vec2(0.0))) - radius;
}

vec4 sampleSafe(vec2 coord, vec2 halfTexel) {
  vec2 uv = clamp(coord, halfTexel, vec2(1.0) - halfTexel);
#ifdef IMPELLER_TARGET_OPENGLES
  uv.y = 1.0 - uv.y;
#endif
  return texture(u_texture_input, uv);
}

void main() {
  vec4 result = vec4(0.0);
  if (u_size.x > 0.0 && u_size.y > 0.0) {
    vec2 halfSize = u_size * 0.5;
    float minHalf = min(halfSize.x, halfSize.y);
    if (minHalf > 0.0) {
      vec2 uv = FlutterFragCoord().xy / u_size;
      vec2 halfTexel = min(vec2(0.5) / u_size, vec2(0.5));
      float strength = clamp(u_strength, 0.0, 0.25);

      if (strength <= 0.0001) {
        result = sampleSafe(uv, halfTexel);
      } else {
        float r = clamp(u_radius, 0.0, minHalf);
        vec2 p = (uv - vec2(0.5)) * u_size;
        float dist = roundedRectSDF(p, halfSize, r);

        // Center-flat / edge-only optical meniscus bending so labels and icons stay sharp.
        float edgeBand = max(minHalf * 0.44, 1.0);
        float inward = max(-dist, 0.0);
        float rimT = 1.0 - smoothstep(0.0, edgeBand, inward);
        float rimCurve = smoothstep(0.0, 1.0, rimT) * rimT;

        // Analytical outward SDF normal, safe at corners and axes.
        vec2 q = abs(p) - halfSize + vec2(r);
        vec2 sgn = vec2(p.x < 0.0 ? -1.0 : 1.0, p.y < 0.0 ? -1.0 : 1.0);
        vec2 grad;
        if (q.x > 0.0 || q.y > 0.0) {
          vec2 mq = max(q, vec2(0.0));
          float len = length(mq);
          grad = len > 1e-5 ? (mq / len) * sgn : vec2(0.0);
        } else {
          grad = (q.x > q.y) ? vec2(sgn.x, 0.0) : vec2(0.0, sgn.y);
        }

        vec2 refractUv = (-grad * (rimCurve * strength * minHalf)) / u_size;
        vec2 baseUv = uv + refractUv;

        float aberration = clamp(u_aberration, 0.0, 1.0);
        vec2 dispUv = refractUv * (0.10 * aberration);

        vec4 cR = sampleSafe(baseUv + dispUv, halfTexel);
        vec4 cG = sampleSafe(baseUv, halfTexel);
        vec4 cB = sampleSafe(baseUv - dispUv, halfTexel);

        // Single-pass 4-tap optical frosting blended gently with dispersed refraction.
        vec2 softStep = vec2(1.35 + strength * 4.0) / u_size;
        vec4 s0 = sampleSafe(baseUv + vec2(softStep.x, softStep.y), halfTexel);
        vec4 s1 = sampleSafe(baseUv + vec2(-softStep.x, softStep.y), halfTexel);
        vec4 s2 = sampleSafe(baseUv + vec2(softStep.x, -softStep.y), halfTexel);
        vec4 s3 = sampleSafe(baseUv + vec2(-softStep.x, -softStep.y), halfTexel);
        vec4 softAvg = (s0 + s1 + s2 + s3) * 0.25;

        // Preserve strict premultiplied alpha invariant (0 <= rgb <= a <= 1).
        float outA = clamp(mix(cG.a, softAvg.a, 0.35), 0.0, 1.0);
        float rFallback = cG.a > 1e-4 ? (cG.r / cG.a) : 0.0;
        float gStraight = cG.a > 1e-4 ? (cG.g / cG.a) : 0.0;
        float bFallback = cG.a > 1e-4 ? (cG.b / cG.a) : 0.0;

        float rStraight = cR.a > 1e-4 ? (cR.r / cR.a) : rFallback;
        float bStraight = cB.a > 1e-4 ? (cB.b / cB.a) : bFallback;

        vec3 dispersedRgb = clamp(vec3(rStraight, gStraight, bStraight), 0.0, 1.0);
        vec3 softRgb = softAvg.a > 1e-4 ? clamp(softAvg.rgb / softAvg.a, 0.0, 1.0) : dispersedRgb;
        vec3 finalRgb = clamp(mix(dispersedRgb, softRgb, 0.35), 0.0, 1.0);

        // Subtle rim luminance lift along the curved glass bevel.
        finalRgb = clamp(finalRgb + vec3(rimCurve * 0.045), 0.0, 1.0);
        result = vec4(finalRgb * outA, outA);
      }
    }
  }
  frag_color = result;
}
