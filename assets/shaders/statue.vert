#version 300 es
// بنات النافورة: مجسّم 3D راكب بالزبط على النافورة الحقيقية. الثابت منه ما بينرسم فوق إشي،
// واللي بيتحرك (إيد أو راس) بياخد لونه من مكانه الحقيقي بصورة الكاميرا.
// نفس الملف لأندرويد ولأداة المعاينة (tools/statue_preview.py). نسخة آيفون بتنعمل من make_ios_shaders.py
//
// Space of a figure: x to her right (left of the picture), y down, z towards the person (metres).
layout(location = 0) in vec3 a_Pos;
layout(location = 1) in vec4 a_Normal;  // w: 1 on her head
layout(location = 2) in vec4 a_Color;   // the metal, without the light of that day. a: how well it was seen
layout(location = 3) in vec4 a_Rig;     // joint (of 255), how much of its turn, zw: see v_From

uniform mat4 u_Mvp;
uniform vec4 u_Parent[36];  // of each of the 12 joints: where its parent took it (3 rows)
uniform vec4 u_Turn[12];    // its own turn (quaternion)
uniform vec4 u_Pivot[12];
uniform vec4 u_Pass;        // x: 1 = draw her as she really stands, 2 = the whole screen (the background)

out vec3 v_Pos;       // where this bit of metal really is
out vec3 v_Rest;      // and its normal there
out vec3 v_Normal;    // its normal now
out vec4 v_Color;     // a: head
out float v_Moved;    // metres
out vec4 v_Now;       // where it is drawn. w: 1 on a hand, -1 where an arm begins
out vec3 v_From;      // a hand covers this bit: how far along x and z there is a bit just like it (metres). z: a_Color.a

vec3 turned(vec4 q, vec3 v) {
  vec3 t = 2.0 * cross(q.xyz, v);
  return v + q.w * t + cross(q.xyz, t);
}

void main() {
  if (u_Pass.x > 1.5) {
    v_Pos = v_Rest = v_Normal = vec3(0.0);
    v_Color = vec4(0.0);
    v_Moved = 0.0;
    v_From = vec3(0.0);
    v_Now = vec4(0.0);
    gl_Position = vec4(gl_VertexID == 1 ? 3.0 : -1.0, gl_VertexID == 2 ? 3.0 : -1.0, 0.0, 1.0);
    return;
  }
  int j = int(a_Rig.x * 255.0 + 0.5);
  // part of a turn: the bend is spread over the metal around the joint, and nothing gets thinner
  float k = a_Rig.y;
  vec4 q = u_Turn[j];
  float s = length(q.xyz);
  if (s > 1e-6) {
    float a = k * atan(s, q.w);
    q = vec4(q.xyz * (sin(a) / s), cos(a));
  } else {
    q = vec4(0.0, 0.0, 0.0, 1.0);
  }
  vec4 d = vec4(turned(q, a_Pos - u_Pivot[j].xyz), 1.0);
  vec3 n = turned(q, a_Normal.xyz);
  vec4 r0 = u_Parent[3 * j];
  vec4 r1 = u_Parent[3 * j + 1];
  vec4 r2 = u_Parent[3 * j + 2];
  vec3 p = vec3(dot(r0, d), dot(r1, d), dot(r2, d));
  v_Now = vec4(p, j == 5 || j == 10 ? k : j == 6 || j == 11 ? 1.0 : j == 2 || j == 7 ? k - 1.0 : 0.0);
  v_Moved = length(p - a_Pos);
  v_Pos = a_Pos;
  v_Rest = a_Normal.xyz;
  v_Normal = vec3(dot(r0.xyz, n), dot(r1.xyz, n), dot(r2.xyz, n));
  v_Color = vec4(a_Color.rgb, a_Normal.w);
  v_From = vec3(floor(a_Rig.zw * 255.0 - 127.5) * 0.002, a_Color.a);
  gl_Position = u_Mvp * vec4(u_Pass.x > 0.5 ? a_Pos : p, 1.0);
}
