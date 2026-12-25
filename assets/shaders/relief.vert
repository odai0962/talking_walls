#version 300 es
// الرسمة بتطلع 3D من الحيط. نفس الملف بيشتغل على أندرويد وعلى أداة المعاينة
// (tools/relief_preview.py). نسخة آيفون: ios/Runner/WallShaders.swift
//
// Wall space: x right, y out of the wall, z down the picture (metres).
layout(location = 0) in vec2 a_Uv;     // place on the picture, 0..1
layout(location = 1) in vec4 a_Shape;  // depth, head weight, shadow, light
layout(location = 2) in vec2 a_Fill;   // where the wall behind the figure takes its colour from

uniform mat4 u_Mvp;
uniform vec3 u_Size;     // picture width, height, and how far depth 1 comes out (metres)
uniform vec4 u_Move;     // rise 0..1, breath, layer (0 wall behind, 1 figure), light strength
uniform mat3 u_HeadRot;
uniform vec3 u_Neck;

out vec2 v_Uv;
out vec3 v_Fill;  // xy: where from, z: how much
out float v_Shade;

void main() {
  vec3 p = vec3((a_Uv.x - 0.5) * u_Size.x, 0.0, (a_Uv.y - 0.5) * u_Size.y);
  v_Uv = a_Uv;
  if (u_Move.z > 0.5) {
    p.y = a_Shape.x * u_Size.z * u_Move.x * (1.0 + u_Move.y * (1.0 - a_Shape.y));
    p = mix(p, u_HeadRot * (p - u_Neck) + u_Neck, a_Shape.y);
    v_Fill = vec3(0.0);
    v_Shade = 1.0 + a_Shape.w * u_Move.w * u_Move.x;
  } else {
    // وين الرسمة لازقة بالحيط (جنب شباك أو أسلاك) ما في إشي بينكشف، فالكاميرا بتضل زي ما هي
    v_Fill = vec3(a_Fill, smoothstep(0.06, 0.22, a_Shape.x));
    v_Shade = 1.0 - a_Shape.z * 0.42 * u_Move.x;
  }
  gl_Position = u_Mvp * vec4(p, 1.0);
}
