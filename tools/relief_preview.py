"""بيوريك كيف الرسمة رح تتحرك وتحكي (وتطلع 3D من الحيط)، قبل ما تبني التطبيق.

الاستعمال:
    python tools/relief_preview.py abu_husam --out abu.mp4
    python tools/relief_preview.py abu_husam --out abu.jpg     (6 لقطات بصورة)
    python tools/relief_preview.py ghazal --out ghazal.jpg     (رسمة مستوية بلا relief)
    python tools/relief_preview.py mannequin --below 35 --out m.jpg   (الناس بتشوفها من تحت)

بيشغّل نفس ملفات الـ shader اللي بالتطبيق (assets/shaders/relief.*) على كرت
الشاشة، فاللي بتشوفه هون هو اللي بيطلع عالموبايل. الكاميرا الوهمية بتلف من
يمين لشمال قدّام الحيط.

بده: pip install numpy opencv-python moderngl av
"""
import argparse
import json
import math
import os
import struct
import sys

import cv2
import numpy as np

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
WALLS = os.path.join(ROOT, 'assets', 'walls')


def load_relief(path):
    with open(path, 'rb') as f:
        b = f.read()
    if b[:4] != b'TWR1':
        raise SystemExit('ملف العمق مش مزبوط: ' + path)
    nx, ny, mw, mh = struct.unpack_from('<4H', b, 4)
    n, at = nx * ny, 12

    def take(t, count):
        nonlocal at
        a = np.frombuffer(b, t, count, at)
        at += a.nbytes
        return a

    depth = take('<u2', n) / 65535
    fu, fv = take('<i2', n) / 65535, take('<i2', n) / 65535
    head, shadow, light = take('u1', n) / 255, take('u1', n) / 255, take('i1', n) / 127
    mask = take('u1', mw * mh).reshape(mh, mw)
    v, u = np.mgrid[0:ny, 0:nx]
    data = np.c_[u.ravel() / (nx - 1), v.ravel() / (ny - 1), depth, head, shadow, light, fu, fv].astype('f4')
    a = (v[:-1, :-1] * nx + u[:-1, :-1]).ravel()
    idx = np.stack([a, a + nx, a + 1, a + 1, a + nx, a + nx + 1], -1).ravel().astype('u4')
    return data, idx, mask


def load_wall(wall_id):
    with open(os.path.join(WALLS, 'walls.json'), encoding='utf-8') as f:
        wall = next((w for w in json.load(f)['walls'] if w['id'] == wall_id), None)
    if wall is None or not wall.get('face') or not wall.get('referenceImages'):
        raise SystemExit('ما في حيط بصورة ووجه اسمه ' + wall_id)
    return wall


def flat():
    """رسمة مستوية: مربّع واحد بلا عمق، نفس ReliefMesh.flat بالتطبيق."""
    data = np.zeros((4, 8), 'f4')
    data[:, :2] = [[0, 0], [1, 0], [0, 1], [1, 1]]
    return data, np.uint32([0, 2, 1, 1, 2, 3]), np.uint8([[255]])


def rotation(pitch, yaw, roll):
    """x يمين، y لبرا الحيط، z لتحت. موجب: الراس لتحت، ولليمين، ومايل لليمين."""
    cp, sp, cy, sy, cr, sr = (f(a) for a in (pitch, yaw, roll) for f in (math.cos, math.sin))
    rx = np.array([[1, 0, 0], [0, cp, -sp], [0, sp, cp]])
    rz = np.array([[cy, sy, 0], [-sy, cy, 0], [0, 0, 1]])
    ry = np.array([[cr, 0, sr], [0, 1, 0], [-sr, 0, cr]])
    return ry @ rz @ rx


class Relief:
    def __init__(self, wall, size, samples=4):
        import moderngl

        self.gl = moderngl
        self.wall = wall
        self.ctx = moderngl.create_standalone_context()
        self.w, self.h = size
        data, idx, mask = load_relief(os.path.join(WALLS, wall['relief']['file'])) if 'relief' in wall else flat()
        shader = os.path.join(ROOT, 'assets', 'shaders', 'relief')
        with open(shader + '.vert', encoding='utf-8') as f:
            vs = f.read()
        with open(shader + '.frag', encoding='utf-8') as f:
            fs = f.read()
        # على الكمبيوتر الكاميرا صورة عادية. هاد الفرق الوحيد عن الموبايل
        fs = fs.replace('#extension GL_OES_EGL_image_external_essl3 : require\n', '')
        fs = fs.replace('precision highp samplerExternalOES;\n', '').replace('samplerExternalOES', 'sampler2D')
        self.prog = self.ctx.program(vertex_shader=vs, fragment_shader=fs)
        vbo, ibo = self.ctx.buffer(data.tobytes()), self.ctx.buffer(idx.tobytes())
        self.vao = self.ctx.vertex_array(self.prog, [(vbo, '2f 4f 2f', 'a_Uv', 'a_Shape', 'a_Fill')], ibo)
        self.mask = self.ctx.texture((mask.shape[1], mask.shape[0]), 1, mask.tobytes(), alignment=1)
        self.mask.repeat_x = self.mask.repeat_y = False
        self.back = self.ctx.program(
            vertex_shader='#version 330\nin vec2 p; out vec2 n; void main(){n=p; gl_Position=vec4(p,0.,1.);}',
            fragment_shader='#version 330\nuniform sampler2D c; uniform mat3 m; in vec2 n; out vec4 o;'
                            'void main(){o=vec4(texture(c,(m*vec3(n,1.)).xy).rgb,1.);}')
        quad = self.ctx.buffer(np.float32([-1, -1, 1, -1, -1, 1, 1, 1]).tobytes())
        self.back_vao = self.ctx.vertex_array(self.back, [(quad, '2f', 'p')])
        self.cam = None
        self.fbo = self.ctx.simple_framebuffer(size, 3, samples=samples)
        self.out = self.ctx.simple_framebuffer(size, 3)

    def draw(self, frame, mvp, size_m, s, figure=True):
        """frame: صورة الكاميرا BGR. mvp: من الحيط للشاشة. size_m: (عرض، طول) الرسمة.
        s: rise, breath, blink, gaze, mouth, glint, head (pitch, yaw, roll بالراديان)."""
        gl, ctx = self.gl, self.ctx
        fh, fw = frame.shape[:2]
        if self.cam is None or self.cam.size != (fw, fh):
            self.cam = ctx.texture((fw, fh), 3, alignment=1)
            self.cam.repeat_x = self.cam.repeat_y = False
        self.cam.write(np.ascontiguousarray(frame).tobytes())
        ndc_to_uv = np.float32([[0.5, 0, 0.5], [0, -0.5, 0.5], [0, 0, 1]])
        self.fbo.use()
        self.fbo.clear(0, 0, 0, 1, depth=1)
        ctx.disable(gl.DEPTH_TEST | gl.BLEND)
        self.cam.use(0)
        self.mask.use(1)
        self.back['c'] = 0
        self.back['m'].write(ndc_to_uv.T.tobytes())
        self.back_vao.render(gl.TRIANGLE_STRIP)
        if figure:
            r = self.wall.get('relief')
            layers = (0, 1) if r else (1,)
            if not r:
                r, s = {'depth': 0}, {**s, 'rise': 0}
            face = self.wall['face']
            p = self.prog
            rise = s.get('rise', 0)
            size3 = (size_m[0], size_m[1], r.get('depth', 0.12) * size_m[0])
            neck = r.get('neck', [0.5, 0.8])
            p['u_Cam'], p['u_Mask'] = 0, 1
            p['u_Mvp'].write(np.float32(mvp).T.tobytes())
            p['u_MvpF'].write(np.float32(mvp).T.tobytes())
            p['u_Size'], p['u_SizeF'] = size3, size3
            p['u_NdcToUv'].write(ndc_to_uv.T.tobytes())
            p['u_HeadRot'].write(np.float32(rotation(*(a * rise for a in s.get('head', (0, 0, 0))))).T.tobytes())
            p['u_Neck'] = ((neck[0] - 0.5) * size3[0], 0.25 * size3[2] * rise, (neck[1] - 0.5) * size3[1])
            box = lambda q: (q['x'], q['y'], q['w'], q['h'])
            eyes = [face['leftEye'], face['rightEye']]
            p['u_Eyes'].write(np.float32([box(e) for e in eyes]).tobytes())
            p['u_Mouth'] = box(face['mouth'])
            p['u_Tilt'] = (*(q.get('tilt', 0) for q in eyes + [face['mouth']]), face['mouth'].get('bow', 0))
            amount, phase = s.get('glint', (0, 0))
            p['u_Glint'] = (r.get('glint', 0) * amount * rise, phase, r.get('lid', 0), 1 if face['mouth'].get('covered') else 0)
            p['u_Iris'].write(np.float32([box(e['iris']) if 'iris' in e else (0, 0, 0, 0) for e in eyes]).tobytes())
            # العيون بتترك مكانها المرسوم شوي شوي وهي طالعة
            gx, gy = s.get('gaze', (0, 0))
            # عمود قدّامها: الجزء اللي وراه بيضل زي ما هو مرسوم. eye: مكان الكاميرا (x، لبرا) كنسبة من العرض
            eye = s.get('eye', (0.5, None))
            free = min(in_view(r.get('post'), e, *eye) for e in eyes)
            k = (rise if self.wall.get('relief') else 1) * free
            p['u_Face'] = (s.get('blink', 0) * free, gx * k, gy * k,
                           s.get('mouth', 0) * in_view(r.get('post'), face['mouth'], *eye))
            t = s.get('time', 0)
            p['u_Wind'] = (r.get('wind', 0) * size3[0] * (0.7 + 0.3 * math.sin(0.37 * t)), 1.5 * t % (2 * math.pi))
            for layer in layers:
                move = (rise, s.get('breath', 0), layer, r.get('light', 0.35))
                p['u_Move'], p['u_MoveF'] = move, move
                if layer:
                    ctx.enable(gl.DEPTH_TEST | gl.BLEND)
                    ctx.blend_func = gl.ONE, gl.ONE_MINUS_SRC_ALPHA
                self.vao.render(gl.TRIANGLES)
        ctx.disable(gl.DEPTH_TEST | gl.BLEND)
        ctx.copy_framebuffer(self.out, self.fbo)
        a = np.frombuffer(self.out.read(components=3, alignment=1), 'u1').reshape(self.h, self.w, 3)
        return a[::-1]


def in_view(post, part, eye_x, eye_out):
    """عمود واقف قدّام الرسمة: قديش هالجزء مكشوف (1 = كله، 0 = العمود قدّامه). نفس inView بالتطبيق.
    eye_x: مكان الكاميرا على عرض الرسمة (0..1). eye_out: بُعدها عن الحيط، نسبة من العرض."""
    if not post or eye_out is None or eye_out <= post['out']:
        return 1.0
    s = post['out'] / eye_out
    gap = abs(part['x'] + (eye_x - part['x']) * s - post['x']) - post['r'] - 0.5 * part['w'] * (1 - s)
    t = max(0.0, min(1.0, (gap - 0.01) / 0.03))
    return t * t * (3 - 2 * t)


def look_at(size, eye, target, fov_y, near=0.05, far=100):
    """مصفوفة الكاميرا بإحداثيات الحيط (x يمين، y لبرا، z لتحت)."""
    eye, target = np.float64(eye), np.float64(target)
    f = (target - eye) / np.linalg.norm(target - eye)
    r = np.cross(f, [0, 0, -1.0])
    r /= np.linalg.norm(r)
    up = np.cross(r, f)
    view = np.eye(4)
    view[:3, :3] = [r, up, -f]
    view[:3, 3] = -view[:3, :3] @ eye
    t = 1 / math.tan(fov_y / 2)
    proj = np.array([[t * size[1] / size[0], 0, 0, 0], [0, t, 0, 0],
                     [0, 0, (far + near) / (near - far), 2 * far * near / (near - far)], [0, 0, -1, 0]])
    return proj @ view


def motion(t, talk, viewer=0.0, rise=1.0, below=0.0, front=0.0, aside=0.0):
    """نفس حركة FaceAnimator بالتطبيق: نفَس، هزّة راس خفيفة، ورمشة.
    front وaside: وين بيطلّع (relief.front وrelief.glance بـ walls.json)."""
    s = math.sin
    head = (0.012 * s(0.9 * t) + talk * (0.020 * s(5.1 * t) + 0.012 * s(8.3 * t + 1)) + 0.08 * below,
            0.014 * s(0.6 * t + 0.7) + talk * 0.014 * s(2.3 * t) + 0.10 * viewer + 0.05 * aside,
            0.008 * s(0.5 * t + 2) + talk * 0.008 * s(3.1 * t))
    b = (t % 3.4) / 0.17
    return {'time': t, 'rise': rise, 'breath': 0.05 * s(1.5 * t), 'head': head,
            'blink': max(0.0, 1 - abs(2 * b - 1)) if b < 1 else 0.0, 
            'gaze': (aside or max(-1, min(1, front + 1.2 * viewer)), max(-1, min(1, 0.6 * below))), 'glint': (talk, 7 * t % (2 * math.pi))}


def fake_speech(t):
    if t % 3.2 > 2.5:
        return 0.0
    return max(0.0, min(1.0, 0.45 + 0.4 * math.sin(13 * t) + 0.3 * math.sin(21.7 * t + 1)))


def main():
    sys.stdout.reconfigure(encoding='utf-8')
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('wall')
    ap.add_argument('--out', default='relief_preview.mp4')
    ap.add_argument('--seconds', type=float, default=10)
    ap.add_argument('--below', type=float, default=4, help='من كم درجة تحت بيطلّع عليها الواحد')
    args = ap.parse_args()
    wall = load_wall(args.wall)
    ref = wall['referenceImages'][0]
    img = cv2.imdecode(np.fromfile(os.path.join(WALLS, ref['file']), np.uint8), cv2.IMREAD_COLOR)
    width = 3.0
    size_m = (width, width * img.shape[0] / img.shape[1])
    size = (720, 900)
    r = Relief(wall, size)
    front, glance = (wall.get('relief', {}).get(k, 0) for k in ('front', 'glance'))
    below = math.radians(args.below)

    def shot(t, angle, s):
        d = 1.55 * width
        eye = (math.sin(angle) * math.cos(below) * d, math.cos(angle) * math.cos(below) * d, math.sin(below) * d)
        mvp = look_at(size, eye, (0, 0, 0), math.radians(46))
        # صورة الكاميرا: الحيط المستوي من هاي الزاوية
        q = np.float64([[-.5, 0, -.5], [.5, 0, -.5], [.5, 0, .5], [-.5, 0, .5]]) * [size_m[0], 1, size_m[1]]
        c = (mvp @ np.c_[q, np.ones(4)].T).T
        px = np.float32((c[:, :2] / c[:, 3:] * [0.5, -0.5] + 0.5) * size)
        h = cv2.getPerspectiveTransform(np.float32([[0, 0], [img.shape[1], 0], img.shape[1::-1], [0, img.shape[0]]]), px)
        cam = cv2.warpPerspective(img, h, size, flags=cv2.INTER_AREA, borderValue=(70, 70, 70))
        return r.draw(cam, mvp, size_m, {**s, 'eye': (eye[0] / width + 0.5, eye[1] / width)})

    if args.out.endswith('.mp4'):
        import av

        c = av.open(args.out, 'w')
        st = c.add_stream('libx264', rate=30)
        st.width, st.height, st.pix_fmt, st.options = *size, 'yuv420p', {'crf': '20'}
        n = int(args.seconds * 30)
        for i in range(n):
            t = i / 30
            ang = 0.6 * math.sin(2 * math.pi * t / args.seconds)
            rise = min(1, max(0, t - 0.5) / 1.5)
            rise = rise * rise * (3 - 2 * rise)
            talk = 1.0 if t > 2 else 0.0
            s = motion(t, talk, ang, rise, below, front)
            s['mouth'] = fake_speech(t) * talk
            for p in st.encode(av.VideoFrame.from_ndarray(np.ascontiguousarray(shot(t, ang, s)), format='bgr24')):
                c.mux(p)
        for p in st.encode():
            c.mux(p)
        c.close()
    else:
        cells = []
        for ang, rise, mouth, blink in ((0, 0, 0, 0), (0, 1, 0, 0), (-0.55, 1, 0, 0), (0.55, 1, 0, 0), (0, 1, 1, 0), (0.2, 1, 0.4, 1)):
            s = motion(1, 0, ang, rise, below, front, glance if ang < -0.5 else 0)
            s.update(mouth=mouth, blink=blink, glint=(mouth, 1.0))
            cells.append(shot(1, ang, s))
        ok, buf = cv2.imencode('.jpg', np.vstack([np.hstack(cells[:3]), np.hstack(cells[3:])]), [1, 90])
        buf.tofile(args.out)
    print('انحفظ', args.out)


if __name__ == '__main__':
    main()
