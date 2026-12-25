#version 300 es
#extension GL_OES_EGL_image_external_essl3 : require
precision highp float;
precision highp samplerExternalOES;
// كل بكسل بياخد لونه من الكاميرا الحية، من مكانه المستوي عالحيط. فألوان الرسمة
// والضو والتشققات كلها حقيقية، وما في أي لون من عندنا.
uniform samplerExternalOES u_Cam;
uniform sampler2D u_Mask;
uniform mat4 u_MvpF;
uniform vec3 u_SizeF;
uniform mat3 u_NdcToUv;
uniform vec4 u_MoveF;
uniform vec4 u_Eyes[2];  // x, y, w, h (w = 0: none)
uniform vec4 u_Mouth;
uniform vec3 u_Tilt;     // slope of each eye and of the lips on the picture
uniform vec4 u_Face;     // blink, gaze x, gaze y, mouth opening

in vec2 v_Uv;
in vec2 v_Fill;
in float v_Shade;
out vec4 o_Color;

// The eyelid unfolds from its crease and slides down over the eye, like a real one:
// the eye behind it stays where it is, and the painted lash line rides on the lid edge.
// Returns the source place, how much to smooth it (stretched paint), and its light.
vec4 eyeSource(vec2 uv, vec4 box, float tilt) {
  vec4 same = vec4(uv, 0.0, 1.0);
  float a = box.z * 0.5;
  float c = box.w * 0.5;
  float dx = (uv.x - box.x) / a;
  if (abs(dx) >= 1.0) return same;
  float v = uv.y - tilt * (uv.x - box.x) - box.y;
  float k = sqrt(1.0 - dx * dx);
  float open = -0.85 * c * k;
  float crease = open - 1.25 * c * k;
  float bottom = c * k;
  float lid = mix(open, bottom, u_Face.x);
  if (v <= crease || v >= bottom) return same;
  if (v < lid) {
    float lash = 0.42 * c * k;
    float up = lid - v;
    float t = clamp((v - crease) / max(lid - lash - crease, 1e-6), 0.0, 1.0);
    float sv = up < lash ? open - up : mix(crease, open - lash, t);
    float skin = u_Face.x * smoothstep(0.0, 0.25, t) * smoothstep(lash * 0.6, lash * 1.4, up);
    return vec4(uv.x, uv.y + sv - v, 0.04 * box.z * skin, 1.0 + 0.16 * skin * k * sin(3.14159265 * t));
  }
  float dy = v / c;
  float f = clamp(1.0 - dx * dx - dy * dy, 0.0, 1.0);
  f = f * (2.0 - f);
  // الجفن بيرمي ظل خفيف عالعين وهو نازل
  float shade = 1.0 - 0.3 * u_Face.x * (1.0 - smoothstep(0.0, 0.35 * c, v - lid));
  return vec4(uv - vec2(u_Face.y * 0.17 * a, u_Face.z * 0.12 * c) * f, 0.0, shade);
}

// Lower lip and chin go down, the upper lip lifts a little.
// z: how far inside the mouth this point is. 0 = on the skin, negative = the soft
// darkening where a lip turns inwards.
vec3 mouthSource(vec2 uv, vec4 box, float tilt) {
  float a = box.z * 0.5;
  float h = box.w;
  float up = 1.6 * h;
  float down = 5.0 * h;
  float dx = (uv.x - box.x) / a;
  float v = uv.y - tilt * (uv.x - box.x) - box.y;
  if (abs(dx) >= 1.5 || v < -up || v > down) return vec3(uv, 0.0);
  // round lips near the mouth, a wide soft pull on the cheeks and the chin
  float lips = max(0.0, 1.0 - dx * dx);
  float skin = 0.5 * (1.0 + cos(3.14159265 * dx / 1.5));
  float d = u_Face.w * h * lips;
  float e = 0.14 * d;
  if (v >= -e && v < d) return vec3(box.x, box.y, clamp((v + e) / max(d + e, 1e-6), 0.001, 1.0));
  float edge = v < 0.0 ? -e - v : v - d;
  float turn = 0.5 * min(1.0, 5.0 * d / h) * (1.0 - smoothstep(0.0, 0.32 * h, edge));
  float sv = v;
  if (v < 0.0) {
    sv = -up + (v + up) * up / max(up - e, 1e-6);
  } else {
    float t = clamp((v - d) / max(down - d, 1e-6), 0.0, 1.0);
    float pull = mix(lips, skin * 0.85, smoothstep(0.0, 0.35, t)) * u_Face.w * h * (1.0 - t) * (1.0 - t);
    sv = max(v - pull, 0.0);
  }
  return vec3(uv.x, uv.y + sv - v, -turn);
}

vec3 camera(vec2 uv) {
  vec4 clip = u_MvpF * vec4((uv.x - 0.5) * u_SizeF.x, 0.0, (uv.y - 0.5) * u_SizeF.y, 1.0);
  vec2 t = (u_NdcToUv * vec3(clip.xy / clip.w, 1.0)).xy;
  t = 1.0 - abs(1.0 - abs(t));  // برا الكادر: انعكاس بدل خطوط ممطوطة
  return texture(u_Cam, t).rgb;
}

void main() {
  if (u_MoveF.z < 0.5) {
    o_Color = vec4(camera(v_Uv + v_Fill) * v_Shade, 1.0);
    return;
  }
  // وهي مستوية تماماً ما في قصّ أبداً: نفس بكسلات الكاميرا
  float mask = texture(u_Mask, v_Uv).r;
  float alpha = mix(1.0, mask, smoothstep(0.0, 0.12, u_MoveF.x));
  if (alpha < 0.004) discard;
  vec2 uv = v_Uv;
  float shade = v_Shade;
  float soft = 0.0;
  float slope = 0.0;
  float grain = 0.0;
  for (int i = 0; i < 2; i++) {
    if (u_Eyes[i].z <= 0.0) continue;
    vec4 e = eyeSource(uv, u_Eyes[i], i == 0 ? u_Tilt.x : u_Tilt.y);
    uv = e.xy;
    shade *= e.w;
    if (e.z > 0.0) {
      soft = e.z;
      slope = i == 0 ? u_Tilt.x : u_Tilt.y;
      grain = 1.35 * u_Eyes[i].w;
    }
  }
  if (u_Mouth.z > 0.0) {
    vec3 m = mouthSource(uv, u_Mouth, u_Tilt.z);
    uv = m.xy;
    if (m.z > 0.0) {
      // جوّا التم: لون الخط الغامق اللي بين الشفايف بالرسمة نفسها، وأغمق لجوّا
      soft = 0.07 * u_Mouth.z;
      slope = u_Tilt.z;
      shade *= mix(0.62, 0.4, smoothstep(0.0, 0.3, m.z)) + 0.3 * smoothstep(0.6, 1.0, m.z);
      grain = 0.0;
    } else {
      shade *= 1.0 + m.z;
    }
  }
  vec3 color = camera(uv);
  if (soft > 0.0) {
    vec2 s = vec2(soft, soft * slope);
    color = (color + camera(uv - 2.0 * s) + camera(uv - s) + camera(uv + s) + camera(uv + 2.0 * s)) * 0.2;
    if (grain > 0.0) {
      // الجفن الممدود بيطلع ناعم زيادة: بنرجّعله خشونة الحيط من تحت العين بشوي
      vec2 g = v_Uv + vec2(0.0, grain);
      vec2 r = vec2(0.3 * soft, 0.0);
      color += camera(g) - 0.25 * (camera(g - r) + camera(g + r) + camera(g - r.yx) + camera(g + r.yx));
      color = max(color, 0.0);
    }
  }
  o_Color = vec4(color * shade * alpha, alpha);
}
