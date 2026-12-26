"""بيحوّل الـ shader تبع أندرويد لنسخة آيفون (Metal)، عشان الاثنين يضلّوا نفس الإشي بالزبط.

الاستعمال (بعد أي تعديل على assets/shaders/relief.*):
    python tools/make_ios_shaders.py

بيستخدم impellerc اللي بينزل مع Flutter (GLSL ← SPIR-V ← Metal)، وبيكتب
ios/Runner/WallShaders.swift. ما تعدّل على الملف اللي بيطلع، عدّل على الأصل.
"""
import os
import re
import shutil
import subprocess
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

# كل القيم بمضاعفات 16 بايت (vec4 وmat4)، فترتيبها بـ Swift ما بيغلط
FIGURE_V = '''layout(set = 0, binding = 0) uniform FigureV {
  mat4 u_Mvp;
  mat4 headRot;
  vec4 size;
  vec4 u_Move;
  vec4 neck;
  vec4 u_Seen;
};
#define u_HeadRot mat3(headRot)
#define u_Size size.xyz
#define u_Neck neck.xyz
#define u_Wind vec2(size.w, neck.w)
'''
FIGURE_F = '''layout(set = 0, binding = 0) uniform FigureF {
  mat4 u_MvpF;
  mat4 ndcToUv;
  vec4 sizeF;
  vec4 u_MoveF;
  vec4 u_Eyes[2];
  vec4 u_Mouth;
  vec4 u_Tilt;
  vec4 u_Face;
  vec4 u_Glint;
  vec4 u_Iris[2];
};
#define u_NdcToUv mat3(ndcToUv)
#define u_SizeF sizeF.xyz
layout(set = 0, binding = 1) uniform sampler2D u_CamY;
layout(set = 0, binding = 2) uniform sampler2D u_CamC;
layout(set = 0, binding = 3) uniform sampler2D u_Mask;
'''
# كاميرا آيفون بتعطي الضو واللون كصورتين (YCbCr full range، BT.601)
CAMERA = '''vec3 cameraColor(vec2 t) {
  float y = texture(u_CamY, t).r;
  vec2 c = texture(u_CamC, t).rg - 0.5;
  return clamp(vec3(y + 1.402 * c.y, y - 0.344136 * c.x - 0.714136 * c.y, y + 1.772 * c.x), 0.0, 1.0);
}
'''
CAMERA_V = '''layout(location = 0) in vec2 a_Pos;
layout(location = 0) out vec2 v_Ndc;
void main() { v_Ndc = a_Pos; gl_Position = vec4(a_Pos, 0.0, 1.0); }
'''
CAMERA_F = '''layout(set = 0, binding = 0) uniform CameraF { mat4 ndcToUv; };
layout(set = 0, binding = 1) uniform sampler2D u_CamY;
layout(set = 0, binding = 2) uniform sampler2D u_CamC;
layout(location = 0) in vec2 v_Ndc;
layout(location = 0) out vec4 o_Color;
''' + CAMERA + '''void main() { o_Color = vec4(cameraColor((mat3(ndcToUv) * vec3(v_Ndc, 1.0)).xy), 1.0); }
'''
STICKER_V = '''layout(set = 0, binding = 0) uniform StickerV { mat4 u_Mvp; vec4 look; };
layout(location = 0) in vec2 a_Pos;
layout(location = 0) out vec2 v_Uv;
void main() {
  v_Uv = vec2(mix(a_Pos.x, 1.0 - a_Pos.x, look.y), a_Pos.y);
  gl_Position = u_Mvp * vec4(a_Pos.x - 0.5, 0.0, a_Pos.y - 0.5, 1.0);
}
'''
STICKER_F = '''layout(set = 0, binding = 0) uniform StickerF { vec4 look; };
layout(set = 0, binding = 1) uniform sampler2D u_Tex;
layout(location = 0) in vec2 v_Uv;
layout(location = 0) out vec4 o_Color;
void main() { o_Color = texture(u_Tex, v_Uv) * look.x; }
'''


def strip(src):
    """بيشيل اللي خاص بأندرويد: الإصدار، الإضافات، والـ uniforms (بنحطهم ببلوك واحد)."""
    src = re.sub(r'^\s*#(version|extension).*\n', '', src, flags=re.M)
    src = re.sub(r'^\s*precision .*;\n', '', src, flags=re.M)
    return re.sub(r'^uniform .*;.*\n', '', src, flags=re.M)


def number(src, word, names):
    """ترتيب ثابت للي بيمرق من الـ vertex للـ fragment."""
    for i, n in enumerate(names):
        src, k = re.subn(r'^%s (\w+) %s;' % (word, n), r'layout(location = %d) %s \1 %s;' % (i, word, n), src, flags=re.M)
        if k != 1:
            raise SystemExit('ما لقيت %s %s' % (word, n))
    return src


def translate(impellerc, folder, name, stage, src):
    path = os.path.join(folder, '%s.%s' % (name, stage))
    with open(path, 'w', encoding='utf-8', newline='\n') as f:
        f.write('#version 460\n' + src)
    out = path + '.metal'
    r = subprocess.run([impellerc, '--metal-ios', '--input=' + path, '--input-type=' + stage, '--sl=' + out,
                        '--spirv=' + path + '.spv', '--verbose'], capture_output=True, text=True)
    if r.returncode:
        raise SystemExit('%s:\n%s%s' % (name, r.stdout, r.stderr))
    with open(out, encoding='utf-8') as f:
        return f.read().replace('\r\n', '\n').strip()


def main():
    sys.stdout.reconfigure(encoding='utf-8')
    flutter = shutil.which('flutter')
    base = os.path.join(os.path.dirname(os.path.realpath(flutter)), 'cache', 'artifacts', 'engine') if flutter else ''
    tool = next((os.path.join(d, f) for d, _, fs in os.walk(base) for f in fs if f in ('impellerc', 'impellerc.exe')), None)
    if not tool:
        raise SystemExit('ما لقيت impellerc. شغّل flutter precache وتأكد إنه flutter بالـ PATH')
    shaders = os.path.join(ROOT, 'assets', 'shaders')
    with open(os.path.join(shaders, 'relief.vert'), encoding='utf-8') as f:
        vs = strip(f.read())
    with open(os.path.join(shaders, 'relief.frag'), encoding='utf-8') as f:
        fs = strip(f.read())
    varyings = ['v_Uv', 'v_Fill', 'v_Shade']
    fs = fs.replace('texture(u_Cam, t).rgb', 'cameraColor(t)')
    parts = [
        ('figure', 'vert', FIGURE_V + number(vs, 'out', varyings)),
        ('figure', 'frag', FIGURE_F + CAMERA + number(number(fs, 'in', varyings), 'out', ['o_Color'])),
        ('camera', 'vert', CAMERA_V), ('camera', 'frag', CAMERA_F),
        ('sticker', 'vert', STICKER_V), ('sticker', 'frag', STICKER_F),
    ]
    out = ['// انكتب لحاله بـ tools/make_ios_shaders.py من assets/shaders/relief.*. ما تعدّل عليه هون.', '', 'enum WallShaders {']
    with tempfile.TemporaryDirectory() as folder:
        for name, stage, src in parts:
            metal = translate(tool, folder, name, stage, src)
            assert '"""' not in metal and '\\' not in metal
            out.append('  static let %s%s = """' % (name, 'Vertex' if stage == 'vert' else 'Fragment'))
            out += [('    ' + line).rstrip() for line in metal.split('\n')]
            out += ['    """', '']
    out[-1] = '}'
    path = os.path.join(ROOT, 'ios', 'Runner', 'WallShaders.swift')
    with open(path, 'w', encoding='utf-8', newline='\n') as f:
        f.write('\n'.join(out) + '\n')
    print('انحفظ', path)


if __name__ == '__main__':
    main()
