#version 300 es
precision highp float;
precision highp sampler2D;
// اللي ورا الإيد لما تنزل: بنعبّيه من اللي حواليه بالصورة الحية (كبير لصغير وبالعكس).
// مرة للّون (سما وشجر ورا النافورة)، ومرة لقديش الصورة الحية أفتح أو أغمق من المجسّم.
in vec2 v_Uv;
uniform sampler2D u_Fine;
uniform sampler2D u_Rough;
uniform sampler2D u_Made; // the figures in the colours we know
uniform vec4 u_Step;  // xy: a pixel of what is read. z: 0 start (colour), 1 smaller, 2 bigger, 3 start (how much lighter). w: how far around the arm (pixels)
out vec4 o_Color;

void main() {
  vec2 s = u_Step.xy;
  if (u_Step.z < 0.5 || u_Step.z > 2.5) {
    // u_Fine: the camera as it is on the screen. u_Rough: the rest picture (b: moves)
    float near = 0.0;
    for (int i = 0; i < 12; i++) {
      float a = 6.2831853 * float(i) / 12.0;
      near = max(near, texture(u_Rough, v_Uv + s * u_Step.w * vec2(cos(a), sin(a))).b);
      near = max(near, texture(u_Rough, v_Uv + 0.5 * s * u_Step.w * vec2(cos(a), sin(a))).b);
    }
    vec3 cam = texture(u_Fine, v_Uv).rgb;
    float metal = texture(u_Rough, v_Uv).a;
    if (u_Step.z < 0.5) {
      // behind the fountain: only from what is not the fountain
      o_Color = vec4(cam, (1.0 - near) * (1.0 - metal));
    } else {
      vec3 k = clamp(cam / max(texture(u_Made, v_Uv).rgb, 0.02), 0.12, 3.0);
      o_Color = vec4(k / (1.0 + k), (1.0 - near) * metal);
    }
  } else if (u_Step.z < 1.5) {
    vec4 sum = vec4(0.0);
    float all = 0.0;
    for (int y = -1; y <= 2; y++) {
      for (int x = -1; x <= 2; x++) {
        vec2 o = vec2(float(x), float(y)) - 0.5;
        float w = exp(-0.5 * dot(o, o));
        vec4 c = texture(u_Fine, v_Uv + s * o);
        sum += w * vec4(c.rgb * c.a, c.a);
        all += w;
      }
    }
    o_Color = vec4(sum.rgb / max(sum.a, 1e-4), clamp(2.0 * sum.a / all, 0.0, 1.0));
  } else {
    vec4 fine = texture(u_Fine, v_Uv);
    vec3 c = vec3(0.0);
    c += texture(u_Rough, v_Uv + s * vec2(0.5, 0.5)).rgb;
    c += texture(u_Rough, v_Uv + s * vec2(-0.5, 0.5)).rgb;
    c += texture(u_Rough, v_Uv + s * vec2(0.5, -0.5)).rgb;
    c += texture(u_Rough, v_Uv + s * vec2(-0.5, -0.5)).rgb;
    o_Color = vec4(mix(0.25 * c, fine.rgb, fine.a), 1.0);
  }
}
