#version 300 es
precision highp float;
precision highp sampler2D;
// كل بكسل بياخد لونه من الكاميرا الحية، من مكانه المستوي عالحيط. فألوان الرسمة
// والضو والتشققات كلها حقيقية، وما في أي لون من عندنا.
uniform sampler2D u_Cam;
uniform sampler2D u_Mask;  // 1 the figure, 0.5 wall right behind it (filled), 0 the wall as it is
uniform mat4 u_MvpF;
uniform vec3 u_SizeF;
uniform mat3 u_NdcToUv;
uniform vec4 u_MoveF;
uniform vec4 u_Eyes[2];  // x, y, w, h (w = 0: none)
uniform vec4 u_Mouth;
uniform vec4 u_Tilt;     // slope of each eye and of the lips on the picture, and how much the lips curve
uniform vec4 u_Face;     // blink, gaze x, gaze y, mouth opening
uniform vec4 u_Glint;    // letters around the mouth catch the light: strength, phase. z: lids made of letters. w: 1 = the mouth is under a moustache
uniform vec4 u_Iris[2];  // x, y, w, h of the painted iris when it can roll over the white (w = 0: the whole eye bends)

in vec2 v_Uv;
in vec3 v_Fill;
in float v_Shade;
out vec4 o_Color;

// The eyelid unfolds from its crease and slides down over the eye, like a real one:
// the eye behind it stays where it is, and the painted lash line rides on the lid edge.
// Returns the source place, how much to smooth it (stretched paint), and its light.
vec4 eyeSource(vec2 uv, vec4 box, float tilt, bool rolls) {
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
    return vec4(uv.x, uv.y + sv - v, 0.04 * box.z * skin * u_Face.x, 1.0 + 0.16 * skin * k * sin(3.14159265 * t));
  }
  float dy = v / c;
  float f = clamp(1.0 - dx * dx - dy * dy, 0.0, 1.0);
  f = f * (2.0 - f);
  // الجفن بيرمي ظل خفيف عالعين وهو نازل
  float shade = 1.0 - 0.3 * u_Face.x * (1.0 - smoothstep(0.0, 0.35 * c, v - lid));
  if (rolls) return vec4(uv, 0.0, shade);
  return vec4(uv - vec2(u_Face.y * 0.17 * a, u_Face.z * 0.12 * c) * f, 0.0, shade);
}

float irisMask(vec2 at, vec4 iris) {
  vec2 d = abs(at - iris.xy) / (0.5 * iris.zw);
  d *= d;
  return 1.0 - smoothstep(0.75, 1.25, dot(d, d));
}

// A big painted iris rolls over the white of the eye, as far as the white goes.
// xy: how far it moved. z: how much this point shows it. w: how much this point shows
// the white it left behind.
vec4 rolled(vec2 uv, vec4 box, vec4 iris) {
  float left = max(iris.x - 0.5 * iris.z - (box.x - 0.5 * box.z), 0.0);
  float right = max(box.x + 0.5 * box.z - (iris.x + 0.5 * iris.z), 0.0);
  vec2 go = vec2(u_Face.y * (u_Face.y < 0.0 ? left : right), u_Face.z * 0.08 * iris.w);
  float now = irisMask(uv - go, iris);
  return vec4(go, now, max(irisMask(uv, iris) - now, 0.0));
}

// The mouth is under a moustache: nothing opens. The moustache lifts, the beard under
// it goes down, and what shows between them is more beard, in the moustache's shade.
vec3 moustacheSource(vec2 uv, vec4 box, float tilt, float bow) {
  float h = box.w;
  float dx = (uv.x - box.x) / (0.5 * box.z);
  float line = tilt * (uv.x - box.x) + bow * dx * dx;
  float v = uv.y - line - box.y;
  float up = 1.7 * h;
  float down = max(2.3 * h - line, 0.8 * h);
  if (abs(dx) >= 2.0 || v < -up || v > down) return vec3(uv, 1.0);
  // تحت النص بس في فراغ صغير، والشنب نفسه بيرتفع معه من الطرف للطرف
  float part = max(0.0, 1.0 - dx * dx);
  float skin = 0.5 * (1.0 + cos(3.14159265 * dx * 0.5));
  float gap = 1.15 * u_Face.w * h * part * sqrt(part);
  float e = 0.8 * u_Face.w * h * skin;
  float d = gap - e;
  float sv = v;
  float shade = 1.0;
  if (v < -e) {
    sv = -up + (v + up) * up / max(up - e, 1e-6);
  } else if (v < d) {
    sv = d - v;
  } else {
    float t = clamp((v - d) / max(down - d, 1e-6), 0.0, 1.0);
    sv = v - d * (1.0 - t) * (1.0 - t);
  }
  // ظل الشنب على اللحية اللي تحته: غامق عند حدّه وبيختفي بالراحة
  if (v >= -e) shade = 1.0 - 0.7 * min(1.0, gap / (0.5 * h)) * (1.0 - smoothstep(0.1, 1.0, (v + e) / max(gap + 0.12 * h, 1e-6)));
  return vec3(uv.x, uv.y + sv - v, shade);
}

// Lower lip and chin go down, the upper lip lifts a little.
// Inside, the paint of each lip rolls in over its edge and sinks into the dark, so the
// opening has no cut line around it.
// z: how deep inside the mouth this point is, 0 = on the skin. w: the tongue, low in
// the middle. shade: a lip gets darker where it turns inwards.
vec4 mouthSource(vec2 uv, vec4 box, float tilt, float bow, out float shade) {
  shade = 1.0;
  float a = box.z * 0.5;
  float h = box.w;
  float up = 1.6 * h;
  float down = 5.0 * h;
  float dx = (uv.x - box.x) / a;
  float v = uv.y - tilt * (uv.x - box.x) - bow * dx * dx - box.y;
  if (abs(dx) >= 1.5 || v < -up || v > down) return vec4(uv, 0.0, 0.0);
  // round lips near the mouth, a wide soft pull on the cheeks and the chin
  float lips = max(0.0, 1.0 - dx * dx);
  float skin = 0.5 * (1.0 + cos(3.14159265 * dx / 1.5));
  float d = u_Face.w * h * lips;
  float e = 0.14 * d;
  float most = 0.5 * min(1.0, 5.0 * d / h);
  if (v >= -e && v < d) {
    float over = v + e;   // under the upper lip: a thin roll, then its shadow
    float under = d - v;  // the lower lip turns in slowly and still catches the light
    float roll = min(0.45 * h, 0.7 * (d + e));
    float deep = min(smoothstep(0.0, 0.3 * roll, over), smoothstep(0.0, roll, under));
    float sv = over < 0.4 * under ? -over : under;
    float tongue = smoothstep(0.35, 0.8, over / max(d + e, 1e-6)) * smoothstep(0.0, 0.45, lips - 0.35) * min(1.0, 1.4 * d / h);
    shade = 1.0 - most;
    return vec4(uv.x, uv.y + sv - v, deep, tongue);
  }
  float edge = v < 0.0 ? -e - v : v - d;
  shade = 1.0 - most * (1.0 - smoothstep(0.0, 0.32 * h, edge));
  float sv = v;
  if (v < 0.0) {
    sv = -up + (v + up) * up / max(up - e, 1e-6);
  } else {
    float t = clamp((v - d) / max(down - d, 1e-6), 0.0, 1.0);
    float pull = mix(lips, skin * 0.85, smoothstep(0.0, 0.35, t)) * u_Face.w * h * (1.0 - t) * (1.0 - t);
    sv = max(v - pull, 0.0);
  }
  return vec4(uv.x, uv.y + sv - v, 0.0, 0.0);
}

vec3 camera(vec2 uv) {
  vec4 clip = u_MvpF * vec4((uv.x - 0.5) * u_SizeF.x, 0.0, (uv.y - 0.5) * u_SizeF.y, 1.0);
  vec2 t = (u_NdcToUv * vec3(clip.xy / clip.w, 1.0)).xy;
  t = 1.0 - abs(1.0 - abs(t));  // برا الكادر: انعكاس بدل خطوط ممطوطة
  return texture(u_Cam, t).rgb;
}

// The figure's paint at one place on the picture, with the lids and lips where they are now.
vec3 painted(vec2 at) {
  vec2 uv = at;
  float shade = 1.0;
  float lid = 0.0;
  float soft = 0.0;
  float slope = 0.0;
  float grain = 0.0;
  float deep = 0.0;
  float tongue = 0.0;
  vec4 iris = vec4(0.0);
  vec2 white = at;
  for (int i = 0; i < 2; i++) {
    if (u_Eyes[i].z <= 0.0) continue;
    vec4 e = eyeSource(uv, u_Eyes[i], i == 0 ? u_Tilt.x : u_Tilt.y, u_Iris[i].z > 0.0);
    uv = e.xy;
    if (u_Iris[i].z > 0.0 && all(lessThan(abs(uv - u_Eyes[i].xy), 0.7 * u_Eyes[i].zw))) {
      iris = rolled(uv, u_Eyes[i], u_Iris[i]);
      // البياض اللي بيبيّن وراه: بياض العين الحقيقي اللي جنبه، معكوس
      float edge = u_Iris[i].x - 0.5 * u_Iris[i].z;
      white = vec2(edge - 0.65 * abs(uv.x - edge), uv.y);
    }
    shade *= e.w;
    if (e.z > 0.0) {
      soft = e.z;
      slope = i == 0 ? u_Tilt.x : u_Tilt.y;
      lid = e.z / (0.04 * u_Eyes[i].z * max(u_Face.x, 0.001));
      grain = (u_Glint.z > 0.0 ? u_Glint.z : 1.35) * u_Eyes[i].w;
    }
  }
  if (u_Mouth.z > 0.0 && u_Glint.w > 0.5) {
    vec3 m = moustacheSource(uv, u_Mouth, u_Tilt.z, u_Tilt.w);
    uv = m.xy;
    shade *= m.z;
  } else if (u_Mouth.z > 0.0) {
    float lip;
    vec4 m = mouthSource(uv, u_Mouth, u_Tilt.z, u_Tilt.w, lip);
    uv = m.xy;
    deep = m.z;
    tongue = m.w;
    shade *= lip;
  }
  vec3 color = camera(uv);
  if (v_Fill.z > 0.0) color = mix(color, camera(uv + v_Fill.xy), v_Fill.z);
  if (iris.z + iris.w > 0.0) {
    color = color * (1.0 - iris.z - iris.w) + camera(uv - iris.xy) * iris.z + camera(white) * iris.w;
  }
  if (soft > 0.0) {
    vec2 s = vec2(soft, soft * slope);
    color = (color + camera(uv - 2.0 * s) + camera(uv - s) + camera(uv + s) + camera(uv + 2.0 * s)) * 0.2;
    if (grain > 0.0 && u_Glint.z > 0.0) {
      // وجه مرسوم من حروف: الجفن بياخد حروف حقيقية من الخد تحت العين، وبيضل أغمق منه شوي
      color = mix(color, camera(at + vec2(0.0, grain)) * 0.78, lid);
    } else if (grain > 0.0) {
      // الجفن الممدود بيطلع ناعم زيادة: بنرجّعله خشونة الحيط من تحت العين بشوي
      vec2 g = at + vec2(0.0, grain);
      vec2 r = vec2(0.3 * soft, 0.0);
      color += camera(g) - 0.25 * (camera(g - r) + camera(g + r) + camera(g - r.yx) + camera(g + r.yx));
      color = max(color, 0.0);
    }
  }
  if (deep > 0.0) {
    // جوّا التم: لون الخط الغامق اللي بين الشفايف بالرسمة نفسها، واللسان من لون الشفة التحتا
    vec2 s = vec2(0.07 * u_Mouth.z, 0.07 * u_Mouth.z * u_Tilt.z);
    vec3 dark = (camera(u_Mouth.xy) + camera(u_Mouth.xy - 2.0 * s) + camera(u_Mouth.xy - s) + camera(u_Mouth.xy + s) + camera(u_Mouth.xy + 2.0 * s)) * 0.2;
    vec2 low = u_Mouth.xy + vec2(0.0, 0.45 * u_Mouth.w);
    vec3 flesh = (camera(low - 2.0 * s) + camera(low - s) + camera(low + s) + camera(low + 2.0 * s)) * 0.25;
    // متوسط الشفة لونه حي، والخط لون ظلها: جوّا التم بيضل من نفس العيلة
    dark = min(dark * 0.7, flesh * 0.32);
    // العتمة تبعت الحد (shade) بتنضرب بعدين، فبنرجّعها هون
    color = mix(color, mix(dark, flesh * 0.42, 0.5 * tongue) / max(shade, 0.3), deep);
  }
  if (u_Glint.x > 0.0) {
    // وهي بتحكي: موجة ضو خفيفة بتطلع من الشفايف، والحروف الفاتحة بس بتلقطها
    float r = length((at - u_Mouth.xy) * vec2(1.0, u_SizeF.y / u_SizeF.x)) / max(u_Mouth.z, 1e-4);
    float wave = 0.5 + 0.5 * cos(2.2 * r - u_Glint.y);
    wave *= wave * wave * smoothstep(0.5, 0.9, r) * (1.0 - smoothstep(1.6, 3.6, r));
    if (wave > 0.01) {
      vec2 s = vec2(0.12 * u_Mouth.z, 0.0);
      vec3 around = 0.25 * (camera(uv - s) + camera(uv + s) + camera(uv - s.yx) + camera(uv + s.yx));
      color *= 1.0 + u_Glint.x * wave * smoothstep(0.02, 0.2, dot(color - around, vec3(0.3333)));
    }
  }
  return color * shade;
}

// A lid or a lip is moving here: its edge is sharp, so it needs finer sampling.
bool moving(vec2 at) {
  if (u_Face.x > 0.0 || (u_Iris[0].z > 0.0 && abs(u_Face.y) + abs(u_Face.z) > 0.001)) {
    for (int i = 0; i < 2; i++) {
      if (all(lessThan(abs(at - u_Eyes[i].xy), vec2(0.5, 1.2) * u_Eyes[i].zw))) return true;
    }
  }
  vec2 m = at - u_Mouth.xy - vec2(0.0, u_Tilt.z * (at.x - u_Mouth.x));
  return u_Face.w > 0.01 && abs(m.x) < 0.5 * u_Mouth.z * (1.0 + u_Glint.w) && abs(m.y) < 1.3 * u_Mouth.w + abs(u_Tilt.w) * (1.0 + u_Glint.w);
}

void main() {
  vec2 dx = dFdx(v_Uv);
  vec2 dy = dFdy(v_Uv);
  float mask = 2.0 * texture(u_Mask, v_Uv).r;
  if (u_MoveF.z < 0.5) {
    vec3 wall = camera(v_Uv);
    float fill = min(mask, 1.0) * v_Fill.z;
    if (fill > 0.0) wall = mix(wall, camera(v_Uv + v_Fill.xy), fill);
    o_Color = vec4(wall * v_Shade, 1.0);
    return;
  }
  // وهي مستوية تماماً ما في قصّ أبداً: نفس بكسلات الكاميرا
  mask = max(mask - 1.0, 0.0);
  float alpha = mix(1.0, mask, smoothstep(0.0, 0.12, u_MoveF.x));
  if (alpha < 0.004) discard;
  int n = moving(v_Uv) ? 4 : 1;
  vec2 o = n == 1 ? vec2(0.0) : vec2(0.125, 0.375);
  vec3 color = vec3(0.0);
  for (int k = 0; k < n; k++) {
    color += painted(v_Uv + o.x * dx + o.y * dy);
    o = vec2(-o.y, o.x);
  }
  color /= float(n);
  o_Color = vec4(color * v_Shade * alpha, alpha);
}
