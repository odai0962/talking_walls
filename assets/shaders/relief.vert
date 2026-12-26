#version 300 es
// الرسمة بتطلع 3D من الحيط. نفس الملف بيشتغل على أندرويد وعلى أداة المعاينة
// (tools/relief_preview.py). نسخة آيفون: ios/Runner/WallShaders.swift
//
// Wall space: x right, y out of the wall, z down the picture (metres).
layout(location = 0) in vec3 a_Uv;     // xy: place on the picture, 0..1. z: how much a cable covers the figure here
layout(location = 1) in vec4 a_Shape;  // depth, head weight, shadow, light
layout(location = 2) in vec4 a_Fill;   // xy: where the wall behind the figure takes its colour from
                                       // zw: where the figure takes its own from, under a cable

uniform mat4 u_Mvp;
uniform vec3 u_Size;     // picture width, height, and how far depth 1 comes out (metres)
uniform vec4 u_Move;     // rise 0..1, breath, layer (0 wall behind, 1 figure), light strength
uniform mat3 u_HeadRot;
uniform vec3 u_Neck;
uniform vec2 u_Wind;     // how far loose cloth sways (metres), and where the wave is now
uniform vec4 u_Seen;     // left, top, right, bottom of what is really there (-1 / 2: the whole side)

out vec2 v_Uv;
out vec3 v_Fill;  // xy: where from, z: how much (both layers)
out float v_Shade;

void main() {
  vec3 p = vec3((a_Uv.x - 0.5) * u_Size.x, 0.0, (a_Uv.y - 0.5) * u_Size.y);
  v_Uv = a_Uv.xy;
  // صورة مقصوصة على شاشة: اللي برا حدودها مش الحيط، فما بيطلع منه إشي
  vec2 inside = smoothstep(u_Seen.xy, u_Seen.xy + 0.12, a_Uv.xy) * (1.0 - smoothstep(u_Seen.zw - 0.12, u_Seen.zw, a_Uv.xy));
  float there = inside.x * inside.y;
  if (u_Move.z > 0.5) {
    p.y = a_Shape.x * u_Size.z * u_Move.x * (1.0 + u_Move.y * (1.0 - a_Shape.y)) * there;
    p = mix(p, u_HeadRot * (p - u_Neck) + u_Neck, a_Shape.y * there);
    // أسلاك قدّام الرسمة: وهي طالعة بتصير قدّامهم، فمكانهم عليها بياخد من الدهان اللي جنبهم
    v_Fill = vec3(a_Fill.zw, a_Uv.z * smoothstep(0.15, 0.75, u_Move.x * there));
    v_Shade = 1.0 + a_Shape.w * u_Move.w * u_Move.x * there;
    if (u_Wind.x > 0.0) {
      // الهوا بيمشي عالقماش: موجة هادية على اللي برا الوجه (الحطة) بس، واللازق بالحيط ما بيتحرك
      float loose = (1.0 - a_Shape.y) * smoothstep(0.08, 0.4, a_Shape.x) * u_Move.x * there;
      float along = 11.0 * a_Uv.x + 6.0 * a_Uv.y - u_Wind.y;
      float across = 17.0 * a_Uv.x - 9.0 * a_Uv.y - 2.0 * u_Wind.y;
      p.y += u_Wind.x * loose * (sin(along) + 0.35 * sin(across));
      p.x += 0.4 * u_Wind.x * loose * cos(along);
      v_Shade += 0.07 * loose * (cos(along) + 0.35 * cos(across));
    }
  } else {
    // وين الرسمة لازقة بالحيط (جنب شباك أو أسلاك) ما في إشي بينكشف، فالكاميرا بتضل زي ما هي
    v_Fill = vec3(a_Fill.xy, smoothstep(0.06, 0.22, a_Shape.x) * there);
    v_Shade = 1.0 - a_Shape.z * 0.42 * u_Move.x * there;
  }
  gl_Position = u_Mvp * vec4(p, 1.0);
}
