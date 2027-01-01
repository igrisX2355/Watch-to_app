#include <flutter/runtime_effect.glsl>

uniform vec2 uHalf;
uniform float uRadius;
uniform float uShift;
uniform float uPressure;
uniform float uLensWidth;
uniform float uFacet;
out vec4 fragColor;

float distanceToEdge(vec2 pos) {
  vec2 delta = abs(pos) - uHalf + vec2(2.0 + uRadius);
  float edge = length(max(delta, vec2(0.0))) + min(max(delta.x, delta.y), 0.0) - uRadius;
  if (uFacet > 0.0) {
    float diagonal = (pos.x - pos.y - uHalf.x - uHalf.y + 4.0 + uFacet) * .70710678;
    edge = max(edge, diagonal);
  }
  return edge;
}

vec4 spectrum(float position) {
  float stop = clamp(position, 0.0, 1.0) * 4.0;
  vec4 color = mix(vec4(110,220,255,0), vec4(255,211,237,143), min(stop,1.0));
  color = mix(color, vec4(255,255,255,250), clamp(stop-1.0,0.0,1.0));
  color = mix(color, vec4(167,250,255,153), clamp(stop-2.0,0.0,1.0));
  color = mix(color, vec4(156,202,255,0), max(stop-3.0,0.0)) / 255.0;
  return vec4(color.rgb * color.a, color.a);
}

vec4 over(vec4 src, vec4 dst) {
  return src + dst * (1.0 - src.a);
}

void main() {
  vec2 pos = FlutterFragCoord().xy - uHalf;
  vec2 offset = vec2(1.0, -1.0) * (0.8 + 1.6 * uPressure);
  vec2 inset = uHalf - 2.0;
  vec2 delta = abs(pos) - inset;
  float depth;
  vec2 split;
  if (min(delta.x, delta.y) <= -max(uRadius, uFacet) - offset.x) {
    depth = -max(delta.x, delta.y);
    vec2 plus = abs(pos + offset) - inset;
    vec2 minus = abs(pos - offset) - inset;
    split = vec2(max(plus.x, plus.y), max(minus.x, minus.y));
  } else {
    depth = -distanceToEdge(pos);
    split = vec2(distanceToEdge(pos + offset), distanceToEdge(pos - offset));
  }
  if (uFacet > 0.0 && depth <= -.5) {
    fragColor = vec4(0.0);
    return;
  }
  float width = 1.0 + uPressure;
  vec2 bands = 1.0 - smoothstep(vec2(width-.35), vec2(width+.35), abs(split));
  float cyan = (104.0/255.0) * bands.x;
  float rose = (99.0/255.0) * bands.y;
  vec4 result = over(vec4(1.0,181.0/255.0,222.0/255.0,1.0)*rose,
                     vec4(149.0/255.0,234.0/255.0,1.0,1.0)*cyan);
  float center = (uShift-.5)*2.0*uHalf.x;
  float span = 1.38*uHalf.x;
  if (uLensWidth > 0.0) {
    float bend = -center*.34*(1.0+uPressure);
    vec4 lens = spectrum(.5 + (pos.x-center-bend)/(span+12.0));
    result = over(lens * (48.0/255.0) * (1.0-smoothstep(uLensWidth-.35,uLensWidth+.35,depth)), result);
  }
  vec4 sweep = spectrum(.5 + (pos.x-center)/span);
  result = over(sweep * (1.0-smoothstep(5.15,5.85,depth)) / 3.0, result);
  fragColor = over(sweep * (1.0-smoothstep(1.65,2.35,depth)),result);
  if (uFacet > 0.0) fragColor *= smoothstep(-.5, .5, depth);
}
