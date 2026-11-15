#version 460 core

#include <flutter/runtime_effect.glsl>

// The page rolls over a cylinder lying across it, the way paper bends when a
// corner is lifted and drawn across. Beyond the roll the page lies upside
// down over itself, its print showing through faintly from behind.
//
// The roll's axis runs through uAxis, across uNormal, which points toward the
// corner being lifted. Measured along uNormal, a point of the page that lay
// s beyond the axis sits on the roll at angle s / r, and past half a turn it
// lies flat again on top, its back facing up.

uniform vec2 uSize;
uniform vec4 uRect;      // where the picture sits: left, top, right, bottom
uniform vec4 uPaper;     // the page color around the picture
uniform vec2 uAxis;
uniform vec2 uNormal;
uniform float uRadius;
uniform float uHasUnder;  // 0 the live page shows through, 1 a picture
uniform float uDark;     // 1 on a dark page: light lifts it rather than shading it
uniform float uShadow;   // how much shadow the roll throws: none as it starts and lands
uniform float uBlank;    // how much plain paper covers the live page, till it has turned
uniform sampler2D uTop;
uniform sampler2D uUnder;

out vec4 fragColor;

const float PI = 3.14159265;

bool onPage(vec2 p) {
  return p.x >= 0.0 && p.y >= 0.0 && p.x <= uSize.x && p.y <= uSize.y;
}

bool onPicture(vec2 p) {
  return p.x >= uRect.x && p.y >= uRect.y && p.x <= uRect.z && p.y <= uRect.w;
}

vec2 pictureUv(vec2 p) {
  return (p - uRect.xy) / (uRect.zw - uRect.xy);
}

vec4 topAt(vec2 p) {
  return onPicture(p) ? texture(uTop, pictureUv(p)) : uPaper;
}

vec4 underAt(vec2 p) {
  if (uHasUnder < 0.5) return uPaper * uBlank;
  return onPicture(p) ? texture(uUnder, pictureUv(p)) : uPaper;
}

// Lit paper: [light] above 1 brightens, below 1 shades.
vec4 lit(vec4 c, float light) {
  if (light < 1.0) {
    float k = uDark > 0.5 ? mix(1.0, light, 0.6) : light;
    return vec4(c.rgb * k, c.a);
  }
  return vec4(mix(c.rgb, vec3(c.a), (light - 1.0)), c.a);
}

// The back of the page: plain paper with the print faintly through it.
vec4 backAt(vec2 src, float light) {
  vec4 print = topAt(src);
  vec4 c = vec4(mix(uPaper.rgb, print.rgb, 0.16), 1.0);
  return lit(c, light);
}

// Darkens whatever is below by [a], keeping it see-through where it was.
vec4 shade(vec4 c, float a) {
  a *= uShadow;
  return vec4(c.rgb * (1.0 - a), c.a * (1.0 - a) + a);
}

// True where the back of the page, rolled or lying flat, is over [q].
bool covered(vec2 q) {
  float r = max(uRadius, 0.5);
  float d = dot(q - uAxis, uNormal);
  if (d > r) return false;
  if (d >= 0.0) {
    float t = asin(clamp(d / r, 0.0, 1.0));
    return onPage(q + uNormal * (r * (PI - t) - d));
  }
  return onPage(q + uNormal * (PI * r - 2.0 * d));
}

// The soft shadow the turned-over page throws on what lies beside it.
float flapShadow(vec2 p) {
  float near = 0.0;
  for (int i = 0; i < 8; i++) {
    float ang = float(i) * PI * 0.25;
    if (covered(p + vec2(cos(ang), sin(ang)) * 7.0)) near += 1.0;
    if (covered(p + vec2(cos(ang + PI * 0.125), sin(ang + PI * 0.125)) * 16.0)) near += 1.0;
  }
  return 0.28 * near / 16.0;
}

// Both shadows together.
float both(float a, float b) {
  return 1.0 - (1.0 - a) * (1.0 - b);
}

void main() {
  vec2 p = FlutterFragCoord().xy;
  vec2 n = uNormal;
  float r = max(uRadius, 0.5);
  float d = dot(p - uAxis, n);

  if (d > r) {
    // Clear of the roll: the next page, in the roll's shadow near it. That
    // includes where the fold meets the edge and the page's own edge has
    // curled away: the roll still hangs over it there.
    vec4 c = underAt(p);
    float a = 0.36 * exp(-(d - r) / (r * 0.6 + 4.0));
    fragColor = shade(c, both(a, flapShadow(p)));
    return;
  }

  if (d >= 0.0) {
    // Under the roll: its upper, back side if the page reaches round that
    // far, otherwise its lower, front side.
    float t = asin(clamp(d / r, 0.0, 1.0));
    vec2 back = p + n * (r * (PI - t) - d);
    if (onPage(back)) {
      // Brightest at the crest, a little shadowed where it meets the flap.
      float s = d / r;
      fragColor = backAt(back, 0.9 + 0.16 * s - 0.08 * (1.0 - s) * (1.0 - s));
      return;
    }
    vec2 front = p + n * (r * t - d);
    if (onPage(front)) {
      // The print bends away from the light and falls into shade toward
      // the crest, under the shadow of the page turned over beside it.
      float k = t / (PI * 0.5);
      vec4 c = topAt(front);
      fragColor = shade(c, both(0.12 + 0.45 * pow(k, 1.2), flapShadow(p)));
      return;
    }
    vec4 c = underAt(p);
    fragColor = shade(c, both(0.36 + 0.1 * (1.0 - d / r), flapShadow(p)));
    return;
  }

  // Behind the axis: the flap lying back over the page, or the page itself.
  vec2 flap = p + n * (PI * r - 2.0 * d);
  if (onPage(flap)) {
    // Lit evenly, darkening toward the fold.
    float k = clamp(-d / (r * 2.0), 0.0, 1.0);
    fragColor = backAt(flap, 0.86 + 0.08 * k);
    return;
  }
  // The flat page, darkening a little where it starts to lift, with the
  // soft shadow the flap throws beside it.
  vec4 c = topAt(p);
  float lifting = 0.12 * clamp(1.0 + d / (r * 0.6), 0.0, 1.0);
  fragColor = shade(c, both(lifting, flapShadow(p)));
}
