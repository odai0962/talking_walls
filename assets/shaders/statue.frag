#version 300 es
precision highp float;
precision highp sampler2D;
// لون كل بكسل من الكاميرا الحية، من مكانه الحقيقي عالنافورة. اللي الكاميرا مش شايفته
// (ورا الإيد، أو قفا الإيد لما تلف) بياخد لونه من يوم ما تصوّرت، بضو اليوم.
uniform sampler2D u_Cam;
uniform sampler2D u_RestTex;  // where everything really is now: rg depth, b moves
uniform sampler2D u_Filled;   // the picture without what moves
uniform sampler2D u_Lighter;  // how much lighter the picture is there than the colours we know: k / (1 + k)
uniform sampler2D u_Tone;     // the same for the whole picture (its colour: white balance)
uniform mat4 u_MvpF;
uniform mat3 u_NdcToUv;
uniform vec4 u_RowF;
uniform vec4 u_Eye;           // the camera, in the figure's space. w: 1 = the background pass
uniform vec4 u_Px;            // xy: 1 / screen, zw: how far around a moving edge (screen uv)
uniform vec4 u_Gain;          // light of today: x + yzw . normal
uniform vec4 u_Tint;
uniform vec4 u_FaceAt[4];     // the face: middle, right, down, out
uniform vec4 u_Mouth;         // x, y, width, how far it opens (metres on the face)
uniform vec4 u_Eyes[2];       // x, y, w, h
uniform vec4 u_Now;           // lids 0 open .. 1 shut, mouth, eyes are shut in the metal, look

in vec3 v_Pos;
in vec3 v_Rest;
in vec3 v_Normal;
in vec4 v_Color;
in float v_Moved;
in vec3 v_From;
in vec4 v_Now;
out vec4 o_Color;

// a place on the screen (y up) in a picture we drew ourselves. In Metal their first row is the top one:
// make_ios_shaders.py changes this line
vec2 screen(vec2 uv) { return uv; }

vec3 cameraAt(vec2 ndc) {
  return texture(u_Cam, (u_NdcToUv * vec3(ndc, 1.0)).xy).rgb;
}

float light(vec3 n) {
  return clamp(u_Gain.x + dot(u_Gain.yzw, n), 0.12, 3.5);
}

// small bumps of cast metal: the slope of a soft noise
vec3 bumps(vec3 p) {
  vec3 i = floor(p);
  vec3 f = p - i;
  vec3 u = f * f * (3.0 - 2.0 * f);
  vec3 g = vec3(0.0);
  for (int c = 0; c < 8; c++) {
    vec3 o = vec3(float(c & 1), float((c >> 1) & 1), float((c >> 2) & 1));
    vec3 h = fract((i + o) * vec3(0.1031, 0.1130, 0.1377));
    h += dot(h, h.yzx + 33.33);
    float v = fract((h.x + h.y) * h.z) - 0.5;
    vec3 w = mix(1.0 - u, u, o);
    vec3 d = (2.0 * o - 1.0) * 6.0 * f * (1.0 - f);
    g += v * vec3(d.x * w.y * w.z, w.x * d.y * w.z, w.x * w.y * d.z);
  }
  return g;
}

// metal the camera does not see now: its own colour, the light of today and the shine of the sky.
// It was learned on an evening. In full sun the same metal is darker where it turns away, and it glitters
vec3 metal(vec3 day, vec3 at, vec3 n, vec3 view) {
  float sun = smoothstep(1.4, 1.95, u_Gain.x + length(u_Gain.yzw));
  vec3 b = bumps(at * 95.0) + 0.6 * bumps(at * 240.0 + 7.0);
  vec3 m = normalize(n + (0.13 + 0.04 * sun) * (b - n * dot(b, n)));
  vec3 sky = normalize(u_Gain.yzw / max(u_Gain.x, 0.05) + vec3(0.0, -0.25, 0.0) + 0.2 * view);
  float half_ = max(dot(m, normalize(sky + view)), 0.0);
  float shine = pow(half_, 24.0);
  float g = dot(day, vec3(0.299, 0.587, 0.114));
  vec3 base = day * light(m) * mix(1.0, 0.72 + 0.6 * smoothstep(-0.3, 0.9, dot(m, sky)), sun);
  vec3 glow = u_Gain.x * shine * (1.1 * day + 0.4 * g * vec3(0.9, 1.2, 1.3));
  // wide and blue from the sky, small and white from the sun
  glow += sun * u_Gain.x * g * (1.5 * pow(half_, 7.0) * vec3(0.5, 1.15, 1.45) + 1.1 * pow(half_, 45.0) * vec3(0.95, 1.1, 1.1));
  return base + glow;
}

// is a moving thing in front of this place, or right beside that?
float hidden(vec2 at, float depth, float onlyMoving, vec2 reach) {
  float h = 0.0;
  for (int i = 0; i < 9; i++) {
    float a = 6.2831853 * float(i) / 8.0;
    vec4 r = texture(u_RestTex, screen(at + (i == 8 ? vec2(0.0) : reach * vec2(cos(a), sin(a)))));
    float z = 16.0 * (r.r + r.g / 255.0);
    h = max(h, smoothstep(0.012, 0.03, depth - z) * max(r.b, 1.0 - onlyMoving) * r.a);
  }
  return h;
}

// Lower lip and chin go down, the upper lip lifts a little. All in metres on the face.
// z: how far inside the mouth (0: on the metal)
vec3 mouthFrom(vec2 uv) {
  float a = u_Mouth.z * 0.5;
  float h = u_Mouth.w;
  float up = 1.2 * h;
  float down = 3.4 * h;
  float dx = (uv.x - u_Mouth.x) / a;
  float v = uv.y - u_Mouth.y;
  if (abs(dx) >= 1.6 || v < -up || v > down) return vec3(uv, 0.0);
  float lips = max(0.0, 1.0 - dx * dx);
  float skin = 0.5 * (1.0 + cos(3.14159265 * dx / 1.6));
  float d = u_Now.y * h * lips;
  float e = 0.16 * d;
  if (v >= -e && v < d) return vec3(u_Mouth.xy, clamp((v + e) / max(d + e, 1e-6), 0.01, 1.0));
  float sv;
  if (v < 0.0) {
    sv = -up + (v + up) * up / max(up - e, 1e-6);
  } else {
    float t = clamp((v - d) / max(down - d, 1e-6), 0.0, 1.0);
    float pull = mix(lips, skin * 0.9, smoothstep(0.0, 0.35, t)) * u_Now.y * h * (1.0 - t) * (1.0 - t);
    sv = max(v - pull, 0.0);
  }
  return vec3(uv.x, uv.y + sv - v, 0.0);
}

// xy: where from, z: light
vec3 lidFrom(vec2 uv, vec4 box) {
  float a = 0.5 * box.z;
  float c = 0.5 * box.w;
  float dx = (uv.x - box.x) / a;
  float v = uv.y - box.y;
  if (abs(dx) >= 1.0 || abs(v) > 3.0 * c) return vec3(uv, 1.0);
  float k = sqrt(1.0 - dx * dx);
  float top = -c * k;
  float low = c * k;
  if (u_Now.z < 0.5) {
    // open in the metal: the lid comes down over the eye, its metal is the lid above
    float edge = mix(top, low, u_Now.x);
    if (v < top || v > edge) return vec3(uv, 1.0);
    float t = (v - top) / max(edge - top, 1e-6);
    return vec3(uv.x, box.y + top - 1.1 * c * k * (1.0 - t), 1.0 + 0.22 * u_Now.x * sin(3.14159265 * min(t, 0.96)) - 0.3 * smoothstep(0.85, 1.0, t));
  }
  // shut in the metal: the lid goes up, and what is under it is the round of the eye
  float open = 1.0 - u_Now.x;
  float edge = mix(low, top, open);
  if (v < top - c || v > low) return vec3(uv, 1.0);
  if (v < edge) {
    float t = (v - top + c) / max(edge - top + c, 1e-6);
    return vec3(uv.x, box.y + mix(top - c, low, t), 1.0 - 0.35 * open * smoothstep(0.8, 1.0, t));
  }
  float r = dx * dx + (v / c) * (v / c);
  float under = smoothstep(0.0, 0.5 * c, v - edge);
  return vec3(uv.x, uv.y, (0.52 + 0.4 * under) * (1.0 - 0.18 * smoothstep(0.1, 0.35, r) * (1.0 - smoothstep(0.35, 0.6, r))));
}

void main() {
  vec2 here = screen(gl_FragCoord.xy * u_Px.xy);
  if (u_Eye.w > 0.5) {
    // the background: the camera, and around what moves the filled picture
    float near = 0.0;
    for (int i = 0; i < 12; i++) {
      float a = 6.2831853 * float(i) / 12.0;
      vec2 o = vec2(cos(a), sin(a)) * u_Px.zw;
      near += texture(u_RestTex, screen(here + o)).b + texture(u_RestTex, screen(here + 0.5 * o)).b;
    }
    near = clamp(near / 5.0 + texture(u_RestTex, screen(here)).b, 0.0, 1.0);
    o_Color = vec4(mix(cameraAt(here * 2.0 - 1.0), texture(u_Filled, screen(here)).rgb, near), 1.0);
    return;
  }
  vec3 n0 = normalize(v_Rest);
  vec3 n1 = normalize(v_Normal);
  vec3 p = v_Pos;
  float shade = 1.0;
  bool alive = false;
  if (v_Color.a > 0.5 && dot(n0, u_FaceAt[3].xyz) > 0.1) {
    vec3 d = p - u_FaceAt[0].xyz;
    vec2 uv = vec2(dot(d, u_FaceAt[1].xyz), dot(d, u_FaceAt[2].xyz));
    vec2 at = uv;
    if (u_Now.x != u_Now.z) {
      for (int i = 0; i < 2; i++) {
        vec3 e = lidFrom(at, u_Eyes[i]);
        at = e.xy;
        shade *= e.z;
      }
    }
    if (u_Now.y > 0.004) {
      vec3 m = mouthFrom(at);
      at = m.xy;
      if (m.z > 0.0) shade *= 1.0 - 0.6 * smoothstep(0.0, 0.35, m.z) * (1.0 - 0.8 * smoothstep(0.6, 1.0, m.z));
    }
    if (at != uv || shade != 1.0) {
      p += (at.x - uv.x) * u_FaceAt[1].xyz + (at.y - uv.y) * u_FaceAt[2].xyz;
      alive = true;
    }
  }
  vec3 day = v_Color.rgb * u_Tint.rgb;
  if (v_Moved < 0.0012 && !alive) {
    // as it is. Only what a hand was hiding needs a colour
    vec3 cam = cameraAt(here * 2.0 - 1.0);
    float h = hidden(here, dot(u_RowF, vec4(v_Pos, 1.0)), 1.0, u_Px.zw);
    // its own colour, as light or dark as what is around it in the live picture
    vec3 k = texture(u_Lighter, screen(here)).rgb;
    vec3 under = day * clamp(u_Gain.x + v_From.z * dot(u_Gain.yzw, n0), 0.12, 3.5) * k / max(1.0 - k, 0.05);
    if (h > 0.0 && abs(v_From.x) + abs(v_From.y) > 0.003) {
      // the moulding runs on beside the hand: the same metal, in the same light
      vec3 q = v_Pos + vec3(v_From.x, 0.0, v_From.y);
      vec4 c = u_MvpF * vec4(q, 1.0);
      vec2 at = c.xy / c.w;
      float free = step(max(abs(at.x), abs(at.y)), 0.995);
      free *= 1.0 - hidden(at * 0.5 + 0.5, dot(u_RowF, vec4(q, 1.0)), 0.0, u_Px.zw);
      under = mix(under, cameraAt(at), free);
    }
    o_Color = vec4(mix(cam, under, h), 1.0);
    return;
  }
  // a little inside of the edge, so no sky sticks to an arm
  vec3 view = normalize(u_Eye.xyz - p);
  float face = dot(view, n0);
  p -= n0 * 0.006 * (1.0 - smoothstep(0.2, 0.6, face));
  vec4 clip = u_MvpF * vec4(p, 1.0);
  vec2 ndc = clip.xy / clip.w;
  float away = smoothstep(0.0012, mix(0.02, 0.005, max(v_Now.w, 0.0)), v_Moved);  // it starts as exactly what the camera sees
  float seen = mix(1.0, smoothstep(0.24, 0.52, face), away) * step(max(abs(ndc.x), abs(ndc.y)), 0.995);
  if (seen > 0.0) seen *= 1.0 - hidden(ndc * 0.5 + 0.5, dot(u_RowF, vec4(p, 1.0)), 0.0, 1.5 * u_Px.xy);
  float now = light(n1);
  float turned = clamp(now / light(n0), 0.62, 1.55);
  vec3 cam = cameraAt(ndc) * turned;
  vec3 tone = texture(u_Tone, vec2(0.5)).rgb;
  tone /= max(1.0 - tone, 0.05);
  vec3 hid = metal(day, v_Pos, n1, normalize(u_Eye.xyz - v_Now.xyz)) * clamp(tone / max(dot(tone, vec3(0.299, 0.587, 0.114)), 0.02), 0.6, 1.6);
  // the camera sees only the back of a hand, and the stone is mirrored in it: once it is away it has its own metal
  seen *= 1.0 - max(v_Now.w, 0.0) * smoothstep(0.004, 0.022, v_Moved);
  if (v_Color.a > 0.5) {
    // the sides of her head are as dark as the dome behind her
    vec3 k = texture(u_Lighter, screen(here)).rgb;
    hid *= mix(vec3(1.0), min(k / max(1.0 - k, 0.05), 1.0), 0.8);
  }
  // much too bright for metal: there is sky in it. Much too dark: what is behind her
  float odd = dot(cam, vec3(0.333)) / (dot(day, vec3(0.333)) * now + 0.03);
  seen *= 1.0 - away * (smoothstep(3.0, 4.2, odd - 1.6 * min(v_Now.w, 0.0)) + 1.0 - smoothstep(0.12, 0.3, odd));
  o_Color = vec4(min(mix(hid, cam, seen) * shade, 1.0), 1.0);
}
