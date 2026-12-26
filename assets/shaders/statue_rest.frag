#version 300 es
precision highp float;
precision highp sampler2D;
// وين كل إشي هلق بالحقيقة: قديش بعيد عن الكاميرا، وهل رح نحرّكه. وكيف لازم يكون لونه من المجسّم لحاله.
in vec3 v_Pos;
in vec3 v_Rest;
in vec4 v_Color;
in float v_Moved;
in vec3 v_From;
uniform vec4 u_Row;   // the camera's depth of a point of the figure
uniform vec4 u_Gain;  // light of today: x + yzw . normal
layout(location = 0) out vec4 o_Color;
layout(location = 1) out vec4 o_Made;

void main() {
  float z = clamp(dot(u_Row, vec4(v_Pos, 1.0)) / 16.0, 0.0, 0.9999);
  float hi = floor(z * 255.0) / 255.0;
  o_Color = vec4(hi, (z - hi) * 255.0, smoothstep(0.0008, 0.0025, v_Moved), 1.0);
  // the same as light() in statue.frag
  float light = clamp(u_Gain.x + v_From.z * dot(u_Gain.yzw, normalize(v_Rest)), 0.12, 3.5);
  o_Made = vec4(min(v_Color.rgb * light, 1.0), 1.0);
}
