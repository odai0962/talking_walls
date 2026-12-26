"""بيحوّل الـ shader تبع أندرويد لنسخة آيفون (Metal)، عشان الاثنين يضلّوا نفس الإشي بالزبط.

الاستعمال (بعد أي تعديل على assets/shaders/relief.* أو statue.*):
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
# بنات النافورة: نفس ملفات statue.*
STATUE_V = '''layout(set = 0, binding = 0) uniform StatueV {
  mat4 u_Mvp;
  vec4 u_Parent[36];
  vec4 u_Turn[12];
  vec4 u_Pivot[12];
  vec4 u_Pass;
};
'''
STATUE_F = '''layout(set = 0, binding = 0) uniform StatueF {
  mat4 u_MvpF;
  mat4 ndcToUv;
  vec4 u_RowF;
  vec4 u_Eye;
  vec4 u_Px;
  vec4 u_Gain;
  vec4 u_Tint;
  vec4 u_FaceAt[4];
  vec4 u_Mouth;
  vec4 u_Eyes[2];
  vec4 u_Now;
};
#define u_NdcToUv mat3(ndcToUv)
layout(set = 0, binding = 1) uniform sampler2D u_CamY;
layout(set = 0, binding = 2) uniform sampler2D u_CamC;
layout(set = 0, binding = 3) uniform sampler2D u_RestTex;
layout(set = 0, binding = 4) uniform sampler2D u_Filled;
layout(set = 0, binding = 5) uniform sampler2D u_Lighter;
layout(set = 0, binding = 6) uniform sampler2D u_Tone;
'''
REST_F = '''layout(set = 0, binding = 0) uniform RestF { vec4 u_Row; vec4 u_Gain; };
'''
FILL_V = '''layout(location = 0) in vec2 a_Pos;
layout(location = 0) out vec2 v_Uv;
void main() { v_Uv = vec2(0.5 + 0.5 * a_Pos.x, 0.5 - 0.5 * a_Pos.y); gl_Position = vec4(a_Pos, 0.0, 1.0); }
'''
FILL_F = '''layout(set = 0, binding = 0) uniform FillF { vec4 u_Step; };
layout(set = 0, binding = 1) uniform sampler2D u_Fine;
layout(set = 0, binding = 2) uniform sampler2D u_Rough;
layout(set = 0, binding = 3) uniform sampler2D u_Made;
'''


def strip(src):
    """بيشيل اللي خاص بأندرويد: الإصدار، الإضافات، والـ uniforms (بنحطهم ببلوك واحد)."""
    src = re.sub(r'^\s*#(version|extension).*\n', '', src, flags=re.M)
    src = re.sub(r'^\s*precision .*;\n', '', src, flags=re.M)
    return re.sub(r'^uniform .*;.*\n', '', src, flags=re.M)


def number(src, word, names):
    """ترتيب ثابت للي بيمرق من الـ vertex للـ fragment."""
    for i, n in enumerate(names):
        if n is None:
            continue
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

    def read(name):
        with open(os.path.join(shaders, name), encoding='utf-8') as f:
            return strip(f.read())

    def change(src, old, new):
        if src.count(old) != 1:
            raise SystemExit('ما لقيت: ' + old)
        return src.replace(old, new)

    # صف 0 بصور Metal هو اللي فوق، وبـ OpenGL اللي تحت
    statue = change(read('statue.frag'), 'vec2 screen(vec2 uv) { return uv; }', 'vec2 screen(vec2 uv) { return vec2(uv.x, 1.0 - uv.y); }')
    statue = change(statue, 'texture(u_Cam, (u_NdcToUv * vec3(ndc, 1.0)).xy).rgb', 'cameraColor((u_NdcToUv * vec3(ndc, 1.0)).xy)')
    between = ['v_Pos', 'v_Rest', 'v_Normal', 'v_Color', 'v_Moved', 'v_From', 'v_Now']
    parts = [
        ('figure', 'vert', FIGURE_V + number(vs, 'out', varyings)),
        ('figure', 'frag', FIGURE_F + CAMERA + number(number(fs, 'in', varyings), 'out', ['o_Color'])),
        ('camera', 'vert', CAMERA_V), ('camera', 'frag', CAMERA_F),
        ('sticker', 'vert', STICKER_V), ('sticker', 'frag', STICKER_F),
        ('statue', 'vert', STATUE_V + number(read('statue.vert').replace('gl_VertexID', 'gl_VertexIndex'), 'out', between)),
        ('statue', 'frag', STATUE_F + CAMERA + number(number(statue, 'in', between), 'out', ['o_Color'])),
        ('rest', 'frag', REST_F + number(read('statue_rest.frag'), 'in', ['v_Pos', 'v_Rest', None, 'v_Color', 'v_Moved', 'v_From'])),
        ('fill', 'vert', FILL_V),
        ('fill', 'frag', FILL_F + number(number(read('statue_fill.frag'), 'in', ['v_Uv']), 'out', ['o_Color'])),
    ]
    out = ['// انكتب لحاله بـ tools/make_ios_shaders.py من assets/shaders. ما تعدّل عليه هون.', '', 'enum WallShaders {']
    with tempfile.TemporaryDirectory() as folder:
        for name, stage, src in parts:
            metal = translate(tool, folder, name, stage, src)
            assert '"""' not in metal and '\\' not in metal
            out.append('  static let %s%s = """' % (name, 'Vertex' if stage == 'vert' else 'Fragment'))
            out += [('    ' + line).rstrip() for line in metal.split('\n')]
            out += ['    """', '']
            # impellerc بيرتّب الصور حسب أول استعمال، فبنكتب وين طلعت كل وحدة
            slots = re.findall(r'texture2d<float> (\w+) \[\[texture\((\d+)\)\]\]', metal)
            if name in ('statue', 'fill') and slots:
                out += ['  static let %sTextures = [%s]' % (name, ', '.join('"%s": %s' % t for t in slots)), '']
    out[-1] = '}'
    path = os.path.join(ROOT, 'ios', 'Runner', 'WallShaders.swift')
    with open(path, 'w', encoding='utf-8', newline='\n') as f:
        f.write('\n'.join(out) + '\n')
    print('انحفظ', path)


if __name__ == '__main__':
    main()
