"""بيرسم بنات النافورة زي ما التطبيق بيرسمهم (نفس الـ shaders ونفس native/statue)، على صورة أو فيديو.

بتستخدمه أدوات التجربة:
    s = Statue('fountain', (عرض, طول), 'st.dll')
    صورة = s.draw(صورة_الكاميرا, K, pose3x4, acts, الوقت)

بده: numpy moderngl (وopencv للأدوات اللي فوقه)
"""
import ctypes as C
import math
import os
import struct

import moderngl
import numpy as np

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
JOINTS, FLOATS = 12, 16


def shader(name):
    with open(os.path.join(ROOT, 'assets', 'shaders', name), encoding='utf-8') as f:
        return f.read().replace('#version 300 es', '#version 330').replace('precision highp float;', '')


def library(path):
    lib = C.CDLL(path)
    f = C.POINTER(C.c_float)
    lib.st_create.restype = C.c_void_p
    lib.st_create.argtypes = [C.c_char_p, C.c_int]
    lib.st_facing.argtypes = [C.c_void_p, f]
    lib.st_acts.argtypes = [C.c_void_p, f, C.c_int, C.c_double]
    lib.st_pose.argtypes = [C.c_void_p, C.c_int, f, C.c_double, f, f]
    lib.st_light.argtypes = [C.c_void_p, C.POINTER(C.c_uint8), C.c_int, C.c_int, C.c_int, f, f, C.c_float, f]
    return lib


def ptr(a, t=C.c_float):
    return a.ctypes.data_as(C.POINTER(t))


class Statue:
    def __init__(self, name, size, dll, ctx=None):
        with open(os.path.join(ROOT, 'assets', 'walls', name + '.statue'), 'rb') as f:
            data = f.read()
        self.lib = library(dll)
        self.h = self.lib.st_create(data, len(data))
        assert self.h, 'مش ملف مجسّم'
        # نفس ترتيب native/statue/statue.cpp
        n, lamps, nv, ni = struct.unpack_from('<4i', data, 4)
        at = 20
        self.fig = []
        for _ in range(n):
            angle, free, shut, first, count = struct.unpack_from('<f4i', data, at)
            v = np.frombuffer(data, '<f4', 3 + 30 + 20, at + 20)
            self.fig.append(dict(angle=angle, shut=shut, first=first, count=count, neck=v[:3], arms=v[3:33].reshape(2, 5, 3), face=v[33:53]))
            at += 20 + 4 * 53
        at += lamps * 28
        self.still = struct.unpack_from('<2i', data, at)
        at += 8
        self.size = W, H = size
        c = self.c = ctx or moderngl.create_standalone_context()
        vb, ib = c.buffer(data[at:at + nv * 24]), c.buffer(data[at + nv * 24:at + nv * 24 + ni * 4])
        self.vertices, self.triangles = nv, ni // 3
        vs = shader('statue.vert')
        self.main = c.program(vertex_shader=vs, fragment_shader=shader('statue.frag'))
        self.rest = c.program(vertex_shader=vs, fragment_shader=shader('statue_rest.frag'))
        quad = '#version 330\nin vec2 a;out vec2 v_Uv;void main(){v_Uv=a*.5+.5;gl_Position=vec4(a,0.,1.);}'
        self.fill = c.program(vertex_shader=quad, fragment_shader=shader('statue_fill.frag'))
        self.show = c.program(vertex_shader=quad, fragment_shader='#version 330\nin vec2 v_Uv;uniform sampler2D u_Cam;out vec4 o;void main(){o=texture(u_Cam,vec2(v_Uv.x,1.-v_Uv.y));}')
        layout = [(vb, '3f4 4x1 4f1 4f1', 'a_Pos', 'a_Color', 'a_Rig')]
        raw = np.frombuffer(data, np.uint8, nv * 24, at).reshape(nv, 24)
        nb = c.buffer((raw[:, 12:16].view(np.int8).astype('f4') / 127).tobytes())
        layout.append((nb, '4f4', 'a_Normal'))
        self.va = c.vertex_array(self.main, layout, ib)
        self.qb = c.vertex_array(self.main, layout)  # الخلفية: مثلث بيغطّي الشاشة
        self.vr = c.vertex_array(self.rest, layout, ib)
        qb = c.buffer(np.float32([-1, -1, 1, -1, -1, 1, 1, 1]).tobytes())
        self.qf, self.qs = (c.vertex_array(p, [(qb, '2f', 'a')]) for p in (self.fill, self.show))
        t = lambda w, h, k=4: c.texture((w, h), k)
        self.cam = t(W, H, 3)
        self.rt = t(W // 2, H // 2)
        self.rt.filter = (moderngl.NEAREST, moderngl.NEAREST)
        self.rm = t(W // 2, H // 2)
        self.rf = c.framebuffer([self.rt, self.rm], c.depth_renderbuffer((W // 2, H // 2)))
        self.down, w, h = [], W // 2, H // 2
        while min(w, h) > 2:
            self.down.append(t(w, h))
            w, h = (w + 1) // 2, (h + 1) // 2
        self.up = [t(*x.size) for x in self.down]
        # وقديش الصورة أفتح من المجسّم: نص الدقة بتكفّي
        self.down2, self.up2 = [t(*x.size) for x in self.down[1:]], [t(*x.size) for x in self.down[1:]]
        for x in [self.cam, self.rm] + self.down + self.up + self.down2 + self.up2:
            x.filter, x.repeat_x, x.repeat_y = (moderngl.LINEAR, moderngl.LINEAR), False, False
        self.ms = c.framebuffer([c.renderbuffer((W, H), 4, samples=4)], c.depth_renderbuffer((W, H), samples=4))
        self.out = c.framebuffer([c.renderbuffer((W, H), 4)])
        self.gain = np.float32([1, 0, 0, 0])
        self.frames = 0

    def set(self, p, **k):
        for a, b in k.items():
            if a not in p:
                continue
            if isinstance(b, bytes):
                p[a].write(b)
            else:
                p[a] = b

    def draw(self, bgr, K, pose, acts, now):
        """K: fx fy cx cy بالبكسل. pose: من عالم النافورة للكاميرا. acts: [(مين، شو، وقت، طول، بتحكي، تم)]"""
        W, H = self.size
        c = self.c
        P = np.float32(pose).reshape(3, 4)
        eye = np.float32(-P[:, :3].T @ P[:, 3])
        reach = float(np.clip(0.0095 * K[0] / max(1, np.hypot(eye[0], eye[2])), 3, 16))
        a = np.float32([x for t in acts for x in t] or [0])
        self.lib.st_acts(self.h, ptr(a), len(acts), now)
        g = np.ascontiguousarray((0.114 * bgr[:, :, 0] + 0.587 * bgr[:, :, 1] + 0.299 * bgr[:, :, 2]).astype(np.uint8))
        k = np.float32(K)
        self.lamps = self.lib.st_light(self.h, ptr(g, C.c_uint8), W, H, W, ptr(k), ptr(np.ascontiguousarray(P)), 1.0 if self.frames == 0 else 0.08, ptr(self.gain))
        self.frames += 1
        self.cam.write(np.ascontiguousarray(bgr[:, :, ::-1]).tobytes())
        near, far = 0.1, 60
        fx, fy, cx, cy = K
        proj = np.array([[2 * fx / W, 0, 2 * cx / W - 1, 0], [0, -2 * fy / H, 1 - 2 * cy / H, 0], [0, 0, (far + near) / (far - near), -2 * far * near / (far - near)], [0, 0, 1, 0]])
        view = np.vstack([P, [0, 0, 0, 1]])
        states = []
        for i, f in enumerate(self.fig):
            j, face = np.zeros(JOINTS * FLOATS, np.float32), np.zeros(4, np.float32)
            busy = self.lib.st_pose(self.h, i, ptr(eye), now, ptr(j), ptr(face))
            s, q = math.sin(f['angle']), math.cos(f['angle'])
            place = np.eye(4)
            place[:3, :3] = [[q, 0, s], [0, 1, 0], [-s, 0, q]]
            states.append((f['first'], f['count'], busy, j.reshape(JOINTS, FLOATS), face, place, f))
        idle = np.tile(np.float32([1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1]), (JOINTS, 1))
        states.append((*self.still, 0, idle, np.zeros(4), np.eye(4), None))
        self.busy = max(s[2] for s in states)
        self.states = states
        ndc = np.float32([0.5, 0, 0.5, 0, -0.5, 0.5, 0, 0, 1]).reshape(3, 3)

        def figure(prog, va, st, rest):
            first, count, busy, j, face, place, f = st
            m = view @ place
            pivots = np.zeros((JOINTS, 4), np.float32)
            if f is not None:
                pivots[1, :3] = f['neck']
                for a_ in range(2):
                    s_, e_, w_, k_, _ = f['arms'][a_]
                    pivots[2 + 5 * a_:7 + 5 * a_, :3] = [s_, e_, e_, w_, k_]
            self.set(prog, u_Mvp=tuple((proj @ m).T.astype('f4').ravel()), u_MvpF=tuple((proj @ m).T.astype('f4').ravel()), u_Gain=(self.gain[0], *(place[:3, :3].T @ self.gain[1:])), u_Row=tuple(m[2].astype('f4')), u_RowF=tuple(m[2].astype('f4')),
                     u_Parent=j[:, :12].astype('f4').tobytes(), u_Turn=j[:, 12:].astype('f4').tobytes(), u_Pivot=pivots.tobytes(), u_Pass=(1.0 if rest else 0.0, 0, 0, 0))
            if not rest:
                e = place[:3, :3].T @ eye
                g_ = place[:3, :3].T @ self.gain[1:]
                self.set(prog, u_Eye=(*e, 0), u_Gain=(self.gain[0], *g_), u_Tint=(1, 1, 1, 1), u_NdcToUv=tuple(ndc.T.ravel()), u_Px=(1 / W, 1 / H, reach / W, reach / H))
                if f is not None:
                    v = f['face']
                    self.set(prog, u_FaceAt=np.float32([[*v[0:3], 0], [*v[3:6], 0], [*v[6:9], 0], [*np.cross(v[3:6], v[6:9]), 0]]).tobytes(), u_Mouth=tuple(v[9:13]), u_Eyes=np.float32([[v[13], v[14], v[17], v[18]], [v[15], v[16], v[17], v[18]]]).tobytes(),
                             u_Now=(face[0], face[1], face[2], 0))
            va.render(vertices=count, first=first)

        c.enable(moderngl.DEPTH_TEST)
        if self.busy >= 1:
            self.rf.use()
            c.clear(1, 1, 0, 0, 1)
            self.rm.write(bytes(self.rm.width * self.rm.height * 4))
            for st in states:
                figure(self.rest, self.vr, st, True)
            c.disable(moderngl.DEPTH_TEST)
            # الكاميرا على الشاشة، وبلا اللي بيتحرك
            tmp = getattr(self, 'tmp', None)
            if tmp is None:
                self.tt = c.texture((W // 2, H // 2), 4)
                self.tt.filter = (moderngl.LINEAR, moderngl.LINEAR)
                tmp = self.tmp = c.framebuffer([self.tt])
            tmp.use()
            self.cam.use(0)
            self.show['u_Cam'] = 0
            self.qs.render(moderngl.TRIANGLE_STRIP)
            self.set(self.fill, u_Fine=0, u_Rough=1, u_Made=2)
            for down, up, kind in ((self.down, self.up, 0.0), (self.down2, self.up2, 3.0)):
                for i, to in enumerate(down):
                    c.framebuffer([to]).use()
                    src = self.tt if i == 0 else down[i - 1]
                    src.use(0)
                    self.rt.use(1)
                    self.rm.use(2)
                    self.fill['u_Step'] = (1 / src.width, 1 / src.height, kind if i == 0 else 1.0, reach / 2 + 1.5)
                    self.qf.render(moderngl.TRIANGLE_STRIP)
                for i in range(len(up) - 1, -1, -1):
                    c.framebuffer([up[i]]).use()
                    down[i].use(0)
                    rough = down[i] if i == len(up) - 1 else up[i + 1]
                    rough.use(1)
                    self.fill['u_Step'] = (1 / rough.width, 1 / rough.height, 2.0, 0)
                    self.qf.render(moderngl.TRIANGLE_STRIP)
        self.ms.use()
        c.clear(0, 0, 0, 1, 1)
        c.disable(moderngl.DEPTH_TEST)
        self.cam.use(0)
        self.rt.use(1)
        self.up[0].use(2)
        self.up2[0].use(3)
        self.down2[-1].use(4)
        self.set(self.main, u_Cam=0, u_RestTex=1, u_Filled=2, u_Lighter=3, u_Tone=4)
        if self.busy == 0:
            self.show['u_Cam'] = 0
            self.qs.render(moderngl.TRIANGLE_STRIP)
        else:
            self.set(self.main, u_Eye=(0, 0, 0, 1), u_Pass=(2, 0, 0, 0), u_Px=(1 / W, 1 / H, reach / W, reach / H), u_NdcToUv=tuple(ndc.T.ravel()))
            self.qb.render(moderngl.TRIANGLES, vertices=3)
            c.enable(moderngl.DEPTH_TEST)
            for st in states:
                figure(self.main, self.va, st, False)
        c.copy_framebuffer(self.out, self.ms)
        return np.frombuffer(self.out.read(components=3), np.uint8).reshape(H, W, 3)[::-1, :, ::-1].copy()
