"""بيجهّز مجسّم (نافورة دوار باريس) من تصوير فيديو حواليه: بنات بيقدروا يفلتوا إيديهم ويرجّعوها.

الخطوات (كلها على الجهاز، بلا نت):
  1. COLMAP: صور من الفيديوهات -> أماكن الكاميرا -> غيمة نقاط (patch_match_stereo + stereo_fusion).
  2. python tools/prepare_statue.py cloud  <fused.ply> <sparse> <work>      بيوقّف النافورة، وبيكمّل قفا الإيدين
  3. colmap poisson_mesher --input_path <work>/cut.ply --output_path <work>/mesh.ply --PoissonMeshing.depth 10 --PoissonMeshing.trim 6
     colmap mesh_simplifier --input_path <work>/mesh.ply --output_path <work>/small.ply
  4. python tools/prepare_statue.py statue <work> <sparse> <images> assets/walls/fountain.statue   الشكل والمفاصل والألوان
  5. python tools/prepare_statue.py weights <xfeat.pt> <eye.f32>      أوزان الشبكة (native/wallvision/eye.h)، مرة وحدة، بدها torch
  6. python tools/prepare_statue.py views  <work> <sparse> <images> <wv.dll> <eye.f32> assets/walls/fountain.views [<more>]   للتعرّف
     <more>: مجلد صور من أوقات ثانية (x.jpg + x.npz فيه مكان الكاميرا)، عشان تعرفها الشبكة بكل إضاءة

أماكن المفاصل والوجوه بـ tools/fountain.json، بالمتر من نص النافورة.

ملف ‎.statue (little endian):
  "STA1", int32: figures, lamps, vertices, indices
  each figure: float angle; int32 free hand (0 her left, 1 her right), eyes shut in the metal, first index, count;
      float neck[3]; for her left arm (x < 0), then her right: shoulder, elbow, wrist, knuckles, finger tips [3 each];
      float face[20]: middle[3], right[3], down[3], mouth x y width opening, eye1 x y, eye2 x y, eye w h, 0
  each lamp: float place[3], normal[3], grey
  int32: first index, count of what never moves
  vertices, 24 bytes: float place[3]; int8 normal[3], 127 on a head; uint8 colour[3] (the metal without the day's light), how well it was seen;
      uint8 joint, how much of its turn, source x, source z (128 = here, 1 = 2 mm: where a covered bit takes its colour)
  uint32 indices
Space: metres, y down along the axis. A figure's space is the world turned so that she faces +z;
x is then to her right, which is the left of the picture.
"""
import json
import os
import struct
import sys

import cv2
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
HEIGHT = 2.71  # نافورة والاس الكبيرة


# ---------------------------------------------------------------- ملفات

def read_ply(path):
    kinds = {'float': '<f4', 'double': '<f8', 'uchar': 'u1', 'uint8': 'u1', 'int': '<i4', 'uint': '<u4', 'float32': '<f4'}
    with open(path, 'rb') as f:
        head = b''
        while not head.rstrip().endswith(b'end_header'):
            line = f.readline()
            if not line:
                raise ValueError('مش ملف ply')
            head += line
        elements = []
        for line in head.decode().splitlines():
            w = line.split()
            if w[0] == 'element':
                elements.append([w[1], int(w[2]), [], None])
            elif w[0] == 'property' and w[1] == 'list':
                elements[-1][3] = (kinds[w[2]], kinds[w[3]])
            elif w[0] == 'property':
                elements[-1][2].append((w[2], kinds[w[1]]))
        out = {}
        for name, count, props, lists in elements:
            d = np.dtype([('n', lists[0]), ('i', lists[1], 3)]) if lists else np.dtype(props)
            a = np.frombuffer(f.read(count * d.itemsize), d)
            out[name] = a['i'].astype(np.int64) if lists else a
    return out


def columns(v, *names):
    return np.stack([v[n] for n in names], 1)


def read_cloud(path):
    v = read_ply(path)['vertex']
    return columns(v, 'x', 'y', 'z').astype(float), columns(v, 'nx', 'ny', 'nz').astype(float), columns(v, 'red', 'green', 'blue')


def write_ply(path, X, N, C):
    d = np.dtype([(n, '<f4') for n in ('x', 'y', 'z', 'nx', 'ny', 'nz')] + [(n, 'u1') for n in ('red', 'green', 'blue')])
    a = np.zeros(len(X), d)
    for i, n in enumerate(('x', 'y', 'z')):
        a[n], a['n' + n] = X[:, i], N[:, i]
    for i, n in enumerate(('red', 'green', 'blue')):
        a[n] = C[:, i]
    props = ''.join('property %s %s\n' % ('uchar' if n in ('red', 'green', 'blue') else 'float', n) for n in d.names)
    with open(path, 'wb') as f:
        f.write(('ply\nformat binary_little_endian 1.0\nelement vertex %d\n%send_header\n' % (len(X), props)).encode())
        f.write(a.tobytes())


# ---------------------------------------------------------------- هندسة

def turn(V, degrees):
    """العالم -> مكان البنت اللي زاويتها degrees."""
    t = np.radians(degrees)
    c, s = np.cos(t), np.sin(t)
    V = np.asarray(V, float)
    return np.stack([c * V[..., 0] - s * V[..., 2], V[..., 1], s * V[..., 0] + c * V[..., 2]], -1)


def unit(V):
    return V / (np.linalg.norm(V, axis=-1, keepdims=True) + 1e-12)


def smooth(t):
    t = np.clip(t, 0, 1)
    return t * t * (3 - 2 * t)


class Near:
    """أقرب نقاط من غيمة."""

    def __init__(self, X):
        self.X = np.ascontiguousarray(X, np.float32)
        self.index = cv2.flann_Index(self.X, dict(algorithm=4, leaf_max_size=16))

    def __call__(self, Q, k):
        out_i, out_d = [], []
        for part in np.array_split(np.ascontiguousarray(Q, np.float32), max(1, len(Q) // 200000 + 1)):
            i, d = self.index.knnSearch(part, k, params=dict(checks=48, sorted=True))
            out_i.append(i)
            out_d.append(d)
        return np.vstack(out_i), np.sqrt(np.maximum(np.vstack(out_d), 0))


def upright(X, N, rec):
    """محور النافورة: كل عمودي على سطح مدوّر بيمرق منه."""
    cams = np.array([i.projection_center() for i in rec.images.values()])
    ups = np.array([-i.cam_from_world().rotation.matrix()[1] for i in rec.images.values()])
    looks = np.array([i.cam_from_world().rotation.matrix()[2] for i in rec.images.values()])
    mid = cams.mean(0)
    # أول تقدير: الكاميرات بتلف حوالين المحور وبتطلّع عليه
    u = unit(np.linalg.svd(cams - mid)[2][2])
    if (ups @ u).sum() < 0:
        u = -u
    A = sum(np.eye(3) - np.outer(d, d) for d in looks)
    b = sum((np.eye(3) - np.outer(d, d)) @ c for d, c in zip(looks, cams))
    o = np.linalg.solve(A, b)
    around = np.median(np.linalg.norm((cams - o) - np.outer((cams - o) @ u, u), axis=1))
    r = np.linalg.norm((X - o) - np.outer((X - o) @ u, u), axis=1)
    h = (X - o) @ u
    ok = (r < 0.24 * around) & (np.abs(h) < 0.45 * around)
    P, M = X[ok], N[ok]
    hh = (P - o) @ u / around
    sel = np.abs(hh) > 0.18  # القبّة والقاعدة: مدوّرين
    P, M = P[sel], M[sel]
    for _ in range(30):
        c = np.cross(M, u)
        n = np.linalg.norm(c, axis=1)
        g = n > 0.35
        e = ((P - o) * c).sum(1)[g] / n[g]
        c = c[g] / n[g][:, None]
        w = 1 / (1 + (e / (0.02 * around)) ** 2)
        a = unit(np.cross(u, [1, 0, 0]))
        b = np.cross(u, a)
        q = (P[g] - o) @ u
        J = np.stack([-(c @ a), -(c @ b), -(c @ a) * q, -(c @ b) * q], 1)
        d = np.linalg.lstsq(J * w[:, None], -e * w, rcond=None)[0]
        o = o + d[0] * a + d[1] * b
        u = unit(u + d[2] * a + d[3] * b)
    hh = (X[ok] - o) @ u
    top, low = np.percentile(hh, 99.97), np.percentile(hh, 0.03)
    s = HEIGHT / (top - low)
    y = -u
    x = unit(np.cross(y, [0, 0, 1.0]))
    R = np.stack([x, y, np.cross(x, y)])
    Y = (X[ok] - o) @ R.T * s
    rr = np.hypot(Y[:, 0], Y[:, 2])
    ang = np.degrees(np.arctan2(Y[:, 0], Y[:, 2]))
    f = (Y[:, 1] < 0.35) & (Y[:, 1] > -0.45) & (rr > 0.2)
    H = np.histogram(ang[f] % 90, bins=45, range=(0, 90))[0]
    k = np.exp(1j * np.radians((np.arange(45) * 2 + 1) * 4))
    t0 = np.degrees(np.angle((H * k).sum())) / 4
    R = turn(np.eye(3), t0).T @ R  # أول بنت على +z
    return R, o, s


def lonely(X, cell=0.012):
    """نقاط طايرة لحالها."""
    k = np.floor(X / cell).astype(np.int64) + 1000
    key = k[:, 0] * 10**8 + k[:, 1] * 10**4 + k[:, 2]
    u, inv, n = np.unique(key, return_inverse=True, return_counts=True)
    total = np.zeros(len(u))
    for a in (-1, 0, 1):
        for b in (-1, 0, 1):
            for c in (-1, 0, 1):
                q = u + a * 10**8 + b * 10**4 + c
                j = np.minimum(np.searchsorted(u, q), len(u) - 1)
                total += np.where(u[j] == q, n[j], 0)
    return total[inv] < max(6, 0.2 * np.median(total))


def marks():
    with open(os.path.join(HERE, 'fountain.json'), encoding='utf-8') as f:
        return json.load(f)


def bones(arm):
    return np.array([arm[k] for k in ('shoulder', 'elbow', 'wrist', 'knuckles', 'tips')], float)


def along(P, a, b):
    """قديش ماشي على العظمة (بالمتر)، وقديش بعيد عنها، وأقرب نقطة عليها."""
    d = b - a
    n = np.linalg.norm(d)
    t = (P - a) @ d / n
    q = a + np.clip(t, 0, n)[:, None] * d / n
    return t, np.linalg.norm(P - q, axis=1), q


def cloud(fused, sparse, work):
    import pycolmap
    X, N, C = read_cloud(fused)
    rec = pycolmap.Reconstruction(sparse)
    R, o, s = upright(X, N, rec)
    X, N = (X - o) @ R.T * s, N @ R.T
    r = np.hypot(X[:, 0], X[:, 2])
    g = (r < 0.85) & (X[:, 1] < 1.12) & (X[:, 1] > -1.9)
    X, N, C = X[g], N[g], C[g]
    g = ~lonely(X)
    X, N, C = X[g], N[g], C[g]
    np.savez(os.path.join(work, 'frame.npz'), R=R, o=o, s=s)
    np.savez(os.path.join(work, 'cloud.npz'), X=X.astype(np.float32), N=N.astype(np.float32), C=C)
    print('نقاط', len(X), 'المقاس', s)
    if os.path.exists(os.path.join(HERE, 'fountain.json')):
        X, N, C = backs(X, N, C)
    write_ply(os.path.join(work, 'cut.ply'), X, N, C)


def backs(X, N, C):
    """قفا الإيد ما حدا صوّره: الإيد مدوّرة، فمنكمّلها من وجهها."""
    near = Near(X)
    more = []
    for f in marks()['figures']:
        P, M = turn(X, f['angle']), turn(N, f['angle'])
        for arm in f['arms']:
            B = bones(arm)
            for a, b, reach in ((B[0], B[1], 0.062), (B[1], B[2], 0.056)):
                t, d, q = along(P, a, b)
                n = np.linalg.norm(b - a)
                g = (d < reach) & (t > (0.03 if a is B[0] else 0)) & (t < n) & (((P - q) * M).sum(1) > 0.4 * d)
                if g.sum() < 50:
                    continue
                more.append((turn(2 * q[g] - P[g], -f['angle']), turn(-M[g], -f['angle']), C[g]))
    if not more:
        return X, N, C
    Y, M, D = (np.concatenate(v) for v in zip(*more))
    _, d = near(Y, 3)
    g = d[:, 2] > 0.016
    print('نقاط قفا الإيدين', g.sum())
    return np.vstack([X, Y[g]]), np.vstack([N, M[g]]), np.vstack([C, D[g]])


# ---------------------------------------------------------------- السطح

def surface(field, origin, cell):
    """شبكة من حجم (surface nets): جوّا سالب، برا موجب."""
    s = field < 0
    n = np.array(field.shape)
    corners = np.array([[a, b, c] for a in (0, 1) for b in (0, 1) for c in (0, 1)])
    count = sum(s[a:n[0] - 1 + a, b:n[1] - 1 + b, c:n[2] - 1 + c].astype(np.int8) for a, b, c in corners)
    cells = np.argwhere((count > 0) & (count < 8))
    index = np.full(n - 1, -1, np.int64)
    index[tuple(cells.T)] = np.arange(len(cells))
    total, hits = np.zeros((len(cells), 3)), np.zeros(len(cells))
    v = [field[tuple((cells + c).T)] for c in corners]
    for i in range(8):
        for j in range(i + 1, 8):
            if np.abs(corners[i] - corners[j]).sum() != 1:
                continue
            g = (v[i] < 0) != (v[j] < 0)
            t = v[i][g] / (v[i][g] - v[j][g])
            total[g] += corners[i] + t[:, None] * (corners[j] - corners[i])
            hits[g] += 1
    V = origin + (cells + total / hits[:, None]) * cell
    F = []
    for ax in range(3):
        b, c = (ax + 1) % 3, (ax + 2) % 3
        lo = [slice(None)] * 3
        hi = [slice(None)] * 3
        lo[ax], hi[ax] = slice(0, -1), slice(1, None)
        e = np.argwhere(s[tuple(lo)] != s[tuple(hi)])
        e = e[(e[:, b] > 0) & (e[:, c] > 0) & (e[:, b] < n[b] - 1) & (e[:, c] < n[c] - 1)]
        db, dc = np.eye(3, dtype=int)[b], np.eye(3, dtype=int)[c]
        q = [index[tuple((e - x).T)] for x in (0 * db, db, db + dc, dc)]
        flip = s[tuple(e.T)]
        q = np.stack(q, 1)
        q[~flip] = q[~flip][:, ::-1]
        F += [q[:, [0, 1, 2]], q[:, [0, 2, 3]]]
    F = np.vstack(F)
    return V, F[(F >= 0).all(1)]


def normals(V, F):
    n = np.cross(V[F[:, 1]] - V[F[:, 0]], V[F[:, 2]] - V[F[:, 0]])
    N = np.zeros_like(V)
    for i in range(3):
        np.add.at(N, F[:, i], n)
    return unit(N)


def median_by(index, values, count, least):
    """الوسيط لكل خانة (NaN إذا قليل)."""
    out = np.full(count, np.nan)
    order = np.argsort(index)
    index, values = index[order], values[order]
    at = np.searchsorted(index, np.arange(count + 1))
    for i in range(count):
        if at[i + 1] - at[i] >= least:
            out[i] = np.median(values[at[i]:at[i + 1]])
    return out


def edge_frame(P, angle, side):
    """من عند البنت لوجه الحجر اللي ماسكيته بإيدها: u من نص الوجه لعندها، y، r بُعد عن المحور."""
    q = turn(P, 45 * side)
    return np.stack([-q[..., 0] * side, q[..., 1], q[..., 2]], -1)


def from_edge(P, side):
    q = np.stack([-P[..., 0] * side, P[..., 1], P[..., 2]], -1)
    return turn(q, -45 * side)


class Stone:
    """حرف الحجر بين كل إيدين: نفس المقطع على طوله. منه منرسم اللي كانت الإيد مغطّيته."""

    def __init__(self, X, N, gap):
        P, M = [], []
        for k in range(4):
            p, n = turn(X, 90 * k + 45), turn(N, 90 * k + 45)
            g = (np.abs(p[:, 0]) < gap) & (p[:, 1] > -0.62) & (p[:, 1] < -0.40) & (p[:, 2] > 0.33) & (p[:, 2] < 0.56)
            r = p[g, 2]
            # كل جهة لحالها: المحور مش بالنص بالمليمتر
            P.append(np.stack([p[g, 1], r], 1)), M.append(n[g])
        ref = None
        self.shift = []
        lines = []
        for p, n in zip(P, M):
            face = n[:, 2] > 0.45
            row = ((p[:, 0] + 0.62) / 0.002).astype(int)
            lines.append(median_by(row[face], p[face, 1], 110, 5))
        ref = np.nanmedian(np.array(lines), 0)
        for l in lines:
            self.shift.append(float(np.nanmedian(l - ref)))
        known = np.flatnonzero(~np.isnan(ref))
        self.y = -0.62 + 0.002 * (np.arange(110) + 0.5)
        self.low = self.y[known.max()]
        self.out = cv2.GaussianBlur(np.interp(np.arange(110), known, ref[known])[None].astype(np.float32), (0, 0), 0.8)[0]
        # من تحت: لكل بُعد لوين نازل
        Q, D = np.vstack([p - [0, d] for p, d in zip(P, self.shift)]), np.vstack(M)
        g = D[:, 1] > 0.55
        col = ((Q[g, 1] - 0.33) / 0.004).astype(int)
        low = median_by(col, Q[g, 0], 40, 6)
        known = np.flatnonzero(~np.isnan(low))
        self.r = 0.33 + 0.004 * (np.arange(40) + 0.5)
        self.under = np.interp(np.arange(40), known, low[known]) if len(known) else np.full(40, self.low)

    def line(self, k):
        """المقطع لوجه k: من فوق لتحت على الوجه، وبعدين لجوّا من تحت. (y, r)"""
        g = (self.y > -0.575) & (self.y <= self.low)
        a = np.stack([self.y[g], self.out[g]], 1)
        g = (self.r < a[-1, 1] - 0.002) & (self.r > a[-1, 1] - 0.045)
        b = np.stack([self.under[g], self.r[g]], 1)[::-1]
        b[:, 0] = np.maximum(b[:, 0], self.low - 0.03)
        L = np.vstack([a, b])
        L[:, 1] += self.shift[k]
        return L


# ---------------------------------------------------------------- الإيد

def soft(a, b, k):
    """أصغر رقم، بس بلا حد حاد بين الشكلين."""
    h = np.clip(0.5 + 0.5 * (b - a) / k, 0, 1)
    return b * (1 - h) + a * h - k * h * (1 - h)


def rod(P, a, b, ra, rb):
    d = b - a
    t = np.clip((P - a) @ d / (d @ d), 0, 1)
    return np.linalg.norm(P - a - t[:, None] * d, axis=1) - (ra + (rb - ra) * t)


class Palm:
    """كف بأصابعه. محاوره: من الرسغ لأصل الأصابع، صوب الإبهام، وطالع من باطن الكف."""
    LENGTHS = (0.040, 0.045, 0.042, 0.033)

    def __init__(self, wrist, axes, size, length, bend):
        self.w, self.R, self.size, self.length, self.bend = wrist, axes, size, length, bend

    def at(self, *v):
        return self.w + np.array(v) @ self.R

    @property
    def knuckles(self):
        return self.at(self.length, 0, 0)

    def finger(self, bend):
        return np.cos(bend) * self.R[0] + np.sin(bend) * self.R[2]

    @property
    def tips(self):
        return self.knuckles + 0.042 * self.size * self.finger(self.bend)

    def __call__(self, P):
        s = self.size
        far = np.linalg.norm(P - self.at(self.length * 0.6, 0, 0), axis=1) > 0.11
        out = np.full(len(P), 0.05)
        Q = P[~far]
        body = None
        fingers = None
        for i, across in enumerate((0.0198, 0.0068, -0.0064, -0.0190)):
            low = (0.0, -0.0022, -0.0022, 0.0)[i]  # الكف مقعّر شوي
            k = self.at(self.length - (0.001, 0, 0.0018, 0.0055)[i] * s, across * s, low * s)
            bone = rod(Q, self.at(-0.004, across * 0.45 * s, 0), k, 0.0112 * s, 0.0082 * s)
            body = bone if body is None else soft(body, bone, 0.010 * s)
            r = (0.0070, 0.0073, 0.0070, 0.0060)[i] * s
            n = self.LENGTHS[i] * s
            m = k + 0.48 * n * self.finger(self.bend - 0.06)
            t = m + 0.52 * n * self.finger(self.bend + 0.22) + 0.0012 * s * np.sign(across) * self.R[1]
            f = np.minimum(soft(rod(Q, k, m, r * 1.06, r * 0.98), rod(Q, m, t, r * 0.98, r * 0.80), 0.003 * s), 1)
            fingers = f if fingers is None else soft(fingers, f, 0.0016 * s)
        body = soft(body, fingers, 0.0045 * s)
        # الإبهام: من جنب الرسغ، مفتوح شوي
        a, b = self.at(0.008 * s, 0.012 * s, 0.003 * s), self.at(0.026 * s, 0.027 * s, 0.006 * s)
        c, d = self.at(0.041 * s, 0.037 * s, 0.009 * s), self.at(0.055 * s, 0.042 * s, 0.012 * s)
        thumb = soft(soft(rod(Q, a, b, 0.0118 * s, 0.0098 * s), rod(Q, b, c, 0.0090 * s, 0.0080 * s), 0.005 * s), rod(Q, c, d, 0.0080 * s, 0.0062 * s), 0.003 * s)
        out[~far] = soft(body, thumb, 0.007 * s)
        return out


def fit_palm(P, M, arm, side, start=None, others=None):
    """بيحط الكف مكان الكف الحقيقي: النقاط اللي انشافت من برّا لازم تيجي على سطحه.

    others: أشكال قريبة مش منه (الذراع): نقاطها ما إلها دخل."""
    B = bones(arm)
    f0 = unit(B[3] - B[2])
    n0 = B[4] - B[3]
    n0 = unit(n0 - (n0 @ f0) * f0)
    R0 = np.stack([f0, np.cross(f0, n0) * -side, n0])
    # الإبهام لبرّا (بعيد عن جسمها)، ومحورنا التاني إله
    if R0[1][0] * side < 0:
        R0[1] = -R0[1]
    length = np.linalg.norm(B[3] - B[2])
    d = B[4] - B[3]
    bend = np.arctan2(d @ n0, d @ f0)
    size = arm.get('size', 1.25)

    def make(v):
        t = v[3:6]
        a = np.linalg.norm(t)
        R = R0
        if a > 1e-9:
            K = np.array([[0, -t[2], t[1]], [t[2], 0, -t[0]], [-t[1], t[0], 0]]) / a
            R = R0 @ (np.eye(3) + np.sin(a) * K + (1 - np.cos(a)) * K @ K).T
        return Palm(B[2] + v[0:3], R, size + v[6], length + v[7], bend + v[8])

    v = np.zeros(9) if start is None else np.array(start, float)
    middle = np.zeros(9) if start is None else v.copy()
    keep = np.array([0.006, 0.006, 0.006, 0.15, 0.15, 0.15, 0.05, 0.005, 0.12])  # قديش مسموح يبعد
    step = np.array([1e-4] * 3 + [1e-3] * 3 + [1e-3, 1e-4, 1e-3])
    far = np.linalg.norm(P - (B[2] + B[3]) / 2, axis=1) < 0.085
    if others is not None:
        far &= others(P) > 0.004
    P, M = P[far], M[far]
    for it in range(40):
        hand = make(v)
        reach = 0.014 if it < 12 else 0.009 if it < 24 else 0.006
        e = hand(P)
        h = 1e-3
        slope = unit(np.stack([hand(P + np.eye(3)[i] * h) - e for i in range(3)], 1))
        g = np.flatnonzero((np.abs(e) < reach) & ((slope * M).sum(1) > 0.6))
        if len(g) < 60:
            break
        if len(g) > 3000:
            g = np.random.default_rng(it).permutation(g)[:3000]
        Q, e = P[g], e[g]
        w = 1 / (1 + (e / 0.003) ** 2)
        J = np.stack([(make(v + np.eye(9)[i] * step[i])(Q) - e) / step[i] for i in range(9)], 1)
        k = 300 / len(Q) / 0.003**2
        A = (J * w[:, None]).T @ J * k + np.diag(1 / keep**2)
        d = -np.linalg.solve(A, (J * w[:, None]).T @ e * k + (v - middle) / keep**2)
        v = v + d
        if it > 26 and np.abs(d / keep).max() < 0.01:
            break
    return make(v), v, float(np.median(np.abs(e))), len(g)


class Limb:
    """الذراع: مدوّرة حوالين عظمتها، وقديش طالعة بكل اتجاه من النقاط اللي انشافت."""
    STEP, AROUND = 0.004, 40

    def __init__(self, P, M, B):
        s, e, w = B[:3]
        # خط العظمة، والكوع مدوّر
        a, b = np.linalg.norm(e - s), np.linalg.norm(w - e)
        r = 0.030
        p, q = e + (s - e) / a * r, e + (w - e) / b * r
        t = np.linspace(0, 1, 16)[:, None]
        L = np.vstack([s - (e - s) / a * 0.03, p * (1 - t)**2 + e * 2 * t * (1 - t) + q * t**2, w + (w - e) / b * 0.004])
        self.line = self.even(L)
        self.fit(P, M)

    def even(self, L):
        d = np.r_[0, np.cumsum(np.linalg.norm(np.diff(L, axis=0), axis=1))]
        t = np.arange(0, d[-1], self.STEP)
        return np.stack([np.interp(t, d, L[:, i]) for i in range(3)], 1)

    def frames(self):
        T = unit(np.gradient(self.line, axis=0))
        up = np.cross(self.line[-1] - self.line[len(self.line) // 2], self.line[len(self.line) // 2] - self.line[0])
        U = unit(up - (T @ up)[:, None] * T)
        return T, U, np.cross(T, U)

    def where(self, P):
        d = ((P[:, None] - self.line[None]) ** 2).sum(2) if len(P) * len(self.line) < 4e6 else None
        if d is None:
            i = np.concatenate([((q[:, None] - self.line[None]) ** 2).sum(2).argmin(1) for q in np.array_split(P, len(P) * len(self.line) // 2000000 + 1)])
        else:
            i = d.argmin(1)
        T, U, V = self.frames()
        d = P - self.line[i]
        t = (d * T[i]).sum(1)
        x, y = (d * U[i]).sum(1), (d * V[i]).sum(1)
        return i, t, np.hypot(x, y), np.arctan2(y, x)

    def fit(self, P, M):
        n = len(self.line)
        rough = np.interp(np.linspace(0, 1, n), [0, 0.15, 0.3, 0.45, 0.6, 0.8, 1], [0.044, 0.038, 0.032, 0.028, 0.028, 0.0265, 0.021])
        usual = rough  # البنات الأربعة من نفس القالب تقريباً: من غير نقاط كفاية منضل قراب من هاد
        for turns in range(4):
            T, U, V = self.frames()
            i, t, r, a = self.where(P)
            out = np.cos(a)[:, None] * U[i] + np.sin(a)[:, None] * V[i]
            g = (np.abs(t) < self.STEP) & (r < 1.3 * rough[i] + 0.004) & (r > 0.6 * rough[i]) & ((M * out).sum(1) > 0.45)
            i, r, a = i[g], r[g], a[g]
            x, y = r * np.cos(a), r * np.sin(a)
            C, W = np.zeros((n, 3)), np.zeros(n)
            for k in range(n):
                h = np.abs(i - k) <= 2
                if h.sum() < 30:
                    continue
                # دائرة على النقاط، قريبة من المتوقع
                c = np.array([0, 0, usual[k]])
                # قديش من الدائرة انشاف: ربع دائرة ما بيحدد نصها
                ways = np.bincount(((np.arctan2(y[h], x[h]) + np.pi) / (2 * np.pi) * 12).astype(int) % 12, minlength=12)
                hold = np.array([1.0, 1.0, 3.0]) * (1.2 if (ways > 3).sum() >= 6 else 5.0)
                X, Y = x[h], y[h]
                for _ in range(8):
                    dx, dy = X - c[0], Y - c[1]
                    d = np.hypot(dx, dy) + 1e-9
                    e = d - c[2]
                    w = 1 / (1 + (e / 0.004) ** 2) / len(X) * 60
                    J = np.stack([-dx / d, -dy / d, -np.ones(len(d))], 1)
                    A = (J * w[:, None]).T @ J + np.diag(hold)
                    b = (J * w[:, None]).T @ e + hold * np.array([c[0], c[1], c[2] - usual[k]])
                    c = c - np.linalg.solve(A, b)
                C[k], W[k] = c, 1
            ok = np.flatnonzero(W)
            C = np.stack([np.interp(np.arange(n), ok, C[ok, j]) for j in range(3)], 1)
            C = cv2.GaussianBlur(C.astype(np.float32), (1, 25), 0, sigmaY=5.0, borderType=cv2.BORDER_REPLICATE).astype(float)
            self.line = self.line + 0.8 * (C[:, :1] * U + C[:, 1:2] * V)
            rough = C[:, 2]
        self.radius = rough
        # التفاصيل: عضل وعظم، من النقاط. والقفا مدوّر
        T, U, V = self.frames()
        i, t, r, a = self.where(P)
        out = np.cos(a)[:, None] * U[i] + np.sin(a)[:, None] * V[i]
        g = (np.abs(t) < self.STEP) & (np.abs(r - rough[i]) < 0.007) & ((M * out).sum(1) > 0.4)
        k = ((a[g] + np.pi) / (2 * np.pi) * self.AROUND).astype(int) % self.AROUND
        m = median_by(i[g] * self.AROUND + k, r[g] - rough[i[g]], n * self.AROUND, 4).reshape(n, self.AROUND)
        count = np.bincount(i[g] * self.AROUND + k, minlength=n * self.AROUND).reshape(n, self.AROUND)
        w = np.where(np.isnan(m), 0, np.minimum(count, 30) / 30.0)
        m = np.nan_to_num(m) * w
        blur = lambda q: cv2.GaussianBlur(cv2.copyMakeBorder(q.astype(np.float32), 8, 8, 8, 8, cv2.BORDER_WRAP), (0, 0), 2.4)[8:-8, 8:-8]
        self.more = np.clip(blur(m) / (blur(w) + 0.15), -0.005, 0.005)
        # أول الكتف مخبّى جوّا جسمها
        self.radius = self.radius * (0.78 + 0.22 * smooth((np.arange(n) * self.STEP - 0.012) / 0.035))
        self.seen = blur(w)

    def __call__(self, P):
        """قديش برّا الجلد."""
        i, t, r, a = self.where(P)
        k = (a + np.pi) / (2 * np.pi) * self.AROUND - 0.5
        lo = np.floor(k).astype(int)
        f = k - lo
        fi = np.clip(i + t / self.STEP, 0, len(self.line) - 1.001)
        j = fi.astype(int)
        g = fi - j
        get = lambda jj: self.radius[jj] + self.more[jj, lo % self.AROUND] * (1 - f) + self.more[jj, (lo + 1) % self.AROUND] * f
        R = get(j) * (1 - g) + get(j + 1) * g
        past = np.where((i == 0) | (i == len(self.line) - 1), np.maximum(np.abs(t) - self.STEP / 2, 0), 0)
        return np.hypot(np.maximum(r - R, 0), past) + np.minimum(r - R, 0)

# ---------------------------------------------------------------- البنات

def arm_rig(P, B, first, palm):
    """أي مفصل بيحرّك كل نقطة، وقديش من لفّته."""
    s, e, w, k, f = B
    j = np.full(len(P), first)
    t, _, _ = along(P, s, e)
    v = smooth((t + 0.012) / 0.060)  # الكتف: بيبلّش من جوّا الصدر
    at = lambda a, b, c: (P - b) @ unit(unit(b - a) + unit(c - b))
    u = at(s, e, w)
    g = u > -0.026
    j[g], v[g] = first + 1, smooth((u[g] + 0.026) / 0.052)
    t, _, _ = along(P, e, w)
    n = np.linalg.norm(w - e)
    g &= (u > 0.026) & (t > 0.02)
    j[g], v[g] = first + 2, np.clip((t[g] - 0.02) / (n - 0.035), 0, 1)
    u = at(e, w, k)
    g &= u > -0.014
    j[g], v[g] = first + 3, smooth((u[g] + 0.014) / 0.028)
    # الأصابع، بلا الإبهام
    q = (P - palm.w) @ palm.R.T
    u = at(w, k, f)
    g &= (u > -0.009) & (q[:, 1] < 0.0275 * palm.size)
    j[g], v[g] = first + 4, smooth((u[g] + 0.009) / 0.020)
    return j, v


class Paint:
    """لون الحديد بلا ضو يوم التصوير، من الصور نفسها: اللون = الحديد × (a + b·اتجاه السطح)، ولكل صورة ضوّها."""

    def __init__(self, V, F, N, X, rec, images, R, o, s):
        depth = Depth(V, F)
        near = Near(X)
        real = near(V, 6)[1][:, 5] < 0.0045
        lit = np.flatnonzero(real & (np.hypot(V[:, 0], V[:, 2]) > 0.22) & (V[:, 1] > -0.62) & (V[:, 1] < 0.4))
        self.shots = []
        for i in sorted(rec.images.values(), key=lambda i: i.name):
            path = os.path.join(images, i.name)
            if not os.path.exists(path):
                continue
            img = cv2.imread(path)
            cam = rec.cameras[i.camera_id]
            f, cx, cy, k1 = cam.params
            img = cv2.resize(img, None, fx=0.5, fy=0.5, interpolation=cv2.INTER_AREA)
            q = img.shape[1] / cam.width
            A = np.array([[f * q, 0, cx * q - 0.5], [0, f * q, cy * q - 0.5], [0, 0, 1.0]])
            img = cv2.undistort(img, A, np.array([k1, 0, 0, 0.0]))
            T = i.cam_from_world().matrix()
            P = np.column_stack([T[:, :3] @ R.T, (T[:, :3] @ o + T[:, 3]) * s])
            K = [f * q, f * q, A[0, 2], A[1, 2]]
            shot = dict(img=img, K=K, P=P, eye=-P[:, :3].T @ P[:, 3], depth=depth(K, P, img.shape[1], img.shape[0]))
            c, w = self.sample(shot, V[lit], N[lit])
            g = w > 0.1
            if g.sum() < 400:
                continue
            grey = c[g] @ [0.299, 0.587, 0.114]
            J = np.column_stack([np.ones(g.sum()), N[lit][g]])
            u = np.ones(len(J))
            for _ in range(12):
                k = np.linalg.solve((J * u[:, None]).T @ J + np.diag([1, 60, 60, 60]), (J * u[:, None]).T @ grey)
                u = 1 / (1 + ((grey - J @ k) / 18) ** 2)
            shot['light'] = k / 50
            # بياض كل كاميرا شكل
            shot['white'] = np.median(c[g] / np.maximum(grey, 1)[:, None], 0)
            self.shots.append(shot)
        white = np.median([t['white'] for t in self.shots], 0)
        for t in self.shots:
            t['white'] = t['white'] / white
        k = np.array([t['light'] for t in self.shots])
        self.k = np.median(k / k[:, :1], 0)
        print('صور للألوان', len(self.shots), 'ضو يوم التصوير', np.round(self.k, 2), 'أغمق وأفتح صورة', np.round(k[:, 0].min(), 2), np.round(k[:, 0].max(), 2))

    @staticmethod
    def sample(shot, V, N, room=0.012):
        img, K, P = shot['img'], shot['K'], shot['P']
        h, w = img.shape[:2]
        c = V @ P[:, :3].T + P[:, 3]
        z = np.maximum(c[:, 2], 0.1)
        x, y = K[0] * c[:, 0] / z + K[2], K[1] * c[:, 1] / z + K[3]
        d = shot['eye'] - V
        far = np.linalg.norm(d, axis=1)
        facing = (d * N).sum(1) / far
        ok = (np.abs(look(shot['depth'], x, y) - z) < room) & (facing > 0.25) & (x > 2) & (y > 2) & (x < w - 3) & (y < h - 3)
        x0, y0 = np.clip(np.floor(x).astype(int), 0, w - 2), np.clip(np.floor(y).astype(int), 0, h - 2)
        a, b = (x - x0)[:, None], (y - y0)[:, None]
        I = img.astype(np.float32)
        out = (I[y0, x0] * (1 - a) + I[y0, x0 + 1] * a) * (1 - b) + (I[y0 + 1, x0] * (1 - a) + I[y0 + 1, x0 + 1] * a) * b
        return out[:, ::-1], np.where(ok, (facing - 0.2) ** 2 * (2.5 / far) ** 2, 0)

    def __call__(self, V, N):
        """لون الحديد (0..255)، وقديش متأكدين منه (0: ما حدا صوّره من هون)."""
        middle, total = np.zeros((len(V), 3)), np.zeros(len(V))
        for again in range(2):
            s, t = np.zeros((len(V), 3)), np.zeros(len(V))
            for shot in self.shots:
                c, w = self.sample(shot, V, N)
                g = np.flatnonzero(w > 0)
                l = np.maximum(shot['light'][0] + N[g] @ shot['light'][1:], 0.3 * shot['light'][0])
                c = c[g] / l[:, None] / shot['white']
                w = w[g] * (c.max(1) < 230)  # لمعة، أو سما على حافة
                if again:
                    w = w / (1 + (np.abs(c - middle[g]).sum(1) / 45) ** 2)
                s[g] += c * w[:, None]
                t[g] += w
            middle, total = s / (t[:, None] + 1e-9), t
        return middle, np.clip(total / 0.5, 0, 1)


def grid(lo, hi, cell):
    n = np.ceil((hi - lo) / cell).astype(int) + 1
    return np.stack(np.meshgrid(*(lo[i] + np.arange(n[i]) * cell for i in range(3)), indexing='ij'), -1).reshape(-1, 3), n


def carve(shape, lo, hi, cell, h=0.0012):
    """سطح شكل (سالب جوّا)، واتجاهه من الشكل نفسه."""
    G, n = grid(lo, hi, cell)
    P, T = surface(shape(G).reshape(n), lo, cell)
    P, T = biggest(P, T)
    N = unit(np.stack([shape(P + np.eye(3)[i] * h) - shape(P - np.eye(3)[i] * h) for i in range(3)], 1))
    return P, T, N


def statue(work, sparse, images, out):
    import pycolmap
    z = np.load(os.path.join(work, 'cloud.npz'))
    X, N = z['X'].astype(float), z['N'].astype(float)
    m = read_ply(os.path.join(work, 'small.ply'))
    SV = columns(m['vertex'], 'x', 'y', 'z').astype(float)
    SF = m['face']
    SN = normals(SV, SF)
    z = np.load(os.path.join(work, 'frame.npz'))
    paint = Paint(SV, SF, SN, X, pycolmap.Reconstruction(sparse), images, z['R'], z['o'], float(z['s']))
    near = Near(X)
    spec = marks()
    vertices, index, count = [], [], 0

    def add(P, normal, tris, col, joint=None, weight=None, head=None, source=None, trust=None):
        nonlocal count
        a = np.zeros(len(P), np.dtype([('p', '<f4', 3), ('n', 'i1', 4), ('c', 'u1', 4), ('r', 'u1', 4)]))
        a['p'] = P
        a['n'][:, :3] = np.round(normal * 127)
        if head is not None:
            a['n'][:, 3] = np.round(head * 127)
        a['c'][:, :3] = np.clip(np.round(col), 0, 255)
        a['c'][:, 3] = 255 if trust is None else np.round(255 * trust)
        a['r'][:, 0] = 0 if joint is None else joint
        a['r'][:, 1] = 0 if weight is None else np.round(weight * 255)
        a['r'][:, 2:] = 128
        if source is not None:
            a['r'][:, 2:] = np.clip(np.round(source / 0.002) + 128, 0, 255)
        vertices.append(a)
        index.append(tris + count)
        count += len(P)

    metal, sure = paint(SV, SN)
    # السطح اللي ما حدا صوّره (Poisson مخمّنه): أحسن بلاه، ورا الإيد بتتعبّى من الصورة الحية
    i, d = near(SV, 24)
    gone = d[:, 5] > 0.030
    guess = d[:, 5] > 0.0055  # Poisson مخمّنه: منيح لورا، بس مش لازق بالإيد أو بالراس
    # وقديش بنوثق بلونه: النقاط على نفس السطح، مش مبعثرة على حافة إشي قدّامه
    off = np.abs(((X[i] - SV[:, None]) * SN[:, None]).sum(2))
    same = ((N[i] * SN[:, None]).sum(2) > 0.75).mean(1)
    trust = smooth((same - 0.55) / 0.3) * smooth((0.0022 - np.median(off, 1)) / 0.0012) * smooth((0.006 - d[:, 23]) / 0.003)
    grey = metal @ [0.299, 0.587, 0.114]
    fine = sure * trust * (grey < 2.4 * np.median(grey[sure > 0.5]))
    metal = spread(metal, fine, SF)
    body = np.median(metal[(fine > 0.5) & (SV[:, 1] > -0.4) & (SV[:, 1] < 0.4)], 0)  # لون الحديد المعتاد
    figures = []
    for f in spec['figures']:
        P, M = turn(X, f['angle']), turn(N, f['angle'])
        sq = turn(SV, f['angle'])
        arms = []
        for a, arm in enumerate(f['arms']):
            side = 1 if a else -1
            B = bones(arm)
            g = (np.abs(P - B.mean(0)) < 0.2).all(1)
            limb = Limb(P[g], M[g], B)
            palm, v, e, used = fit_palm(P[g], M[g], arm, side, others=limb)
            e_ = limb.line[np.linalg.norm(limb.line - B[1], axis=1).argmin()]  # الكوع بنص الذراع
            B = np.array([B[0], e_, palm.w, palm.knuckles, palm.tips])
            whole = lambda Q: soft(limb(Q), palm(Q), 0.010)
            cut = unit(B[2] - B[1])
            first = lambda Q: np.maximum(whole(Q), (Q - B[2]) @ cut + 0.004)
            second = lambda Q: np.maximum(whole(Q), -((Q - B[2]) @ cut + 0.012))
            L = limb.line
            pieces = [carve(first, L.min(0) - 0.06, L.max(0) + 0.06, 0.0048, 0.004),
                      carve(second, np.minimum(B[2:].min(0), B[2]) - 0.045, B[2:].max(0) + 0.045, 0.0024)]
            base = None
            done = []
            for Q, T, D in pieces:
                j, w = arm_rig(Q, B, 2 + 5 * a, palm)
                c, k = paint(turn(Q, -f['angle']), turn(D, -f['angle']))
                if base is None:
                    base = body * [0.92, 1.0, 1.06] * np.clip(np.median(c[k > 0.5]) / np.median(body), 0.8, 1.0)
                hand = np.where(j == 5 + 5 * a, w, np.where(j == 6 + 5 * a, 1, 0))
                k = k * (1 - 0.75 * hand)  # الكف: الصور شايفة قفاه بس، والحجر معكوس فيه
                grey = (c @ [0.299, 0.587, 0.114]) / (base @ [0.299, 0.587, 0.114])
                k = k * smooth((grey - 0.4) / 0.3) * smooth((2.6 - grey) / 0.6)
                c = c * k[:, None] + base * (1 - k[:, None])
                # بين الأصابع أغمق: الضو ما بيوصل
                deep = np.min([whole(Q + D * h) / h for h in (0.004, 0.009)], 0)
                c = c * (0.35 + 0.65 * smooth(np.clip(deep, 0, 1)))[:, None]
                done.append((Q, D, T, c, j, w))
            arms.append((B, done))
            # من الشكل الثابت بنشيل الإيد وكل اللي حواليها
            i, _, _, _ = limb.where(sq)
            t = i * limb.STEP - 0.03
            room = 0.003 + 0.020 * smooth((t - 0.012) / 0.05)
            gone |= (limb(sq) < room) & (t > 0.012)
            gone |= guess & (limb(sq) < 0.045) & (t > 0)
            gone |= palm(sq) < np.where(guess, 0.04, 0.016)
            print('%s إيد %d: رقبة الكف غلط %.1f مم من %d نقطة، مكشوف %.0f%%، مثلثات %d + %d' % (
                f['name'], a, e * 1000, used, 100 * (limb.seen > 0.3).mean(), len(pieces[0][1]), len(pieces[1][1])), np.round(v, 3))
        figures.append((f, arms))

    for f in spec['figures']:
        P, neck = turn(SV, f['angle']), np.array(f['neck'])
        d = P - (neck + [0, -0.095, 0.0])
        around = np.linalg.norm(d / [0.125, 0.14, 0.13], axis=1) < 1
        thin = np.where(P[:, 1] > -0.33, 0.7, 1.0)  # الرقبة أرفع
        skin = np.hypot(d[:, 0] / (0.064 * thin), d[:, 2] / (0.095 * thin)) < 1  # راسها نفسه: لازم يضل مسكّر
        gone |= guess & around & ~skin
        gone |= guess & (P[:, 1] > -0.335) & (P[:, 1] < -0.24) & (np.abs(P[:, 0] - neck[0]) < 0.09) & (np.hypot(d[:, 0] / 0.038, d[:, 2] / 0.055) > 1)
    # حرف الحجر ورا الكفوف: منعمله من مقطعه، ولونه من جنب الإيد
    stone = Stone(X, N, 0.020)
    patches = []
    for k in range(4):
        L = stone.line(k)
        s = turn(SV, 90 * k + 45)
        U = np.arange(-0.120, 0.1201, 0.006)
        near = np.min(np.stack([np.hypot(s[:, 1] - y, s[:, 2] - r) for y, r in L]), 0)
        gone |= (np.abs(s[:, 0]) < 0.120) & (s[:, 2] > 0.3) & (near < np.where(guess, 0.05, 0.02))
        G = np.array([[u, y, r] for y, r in L for u in U])
        n = np.gradient(L, axis=0)
        n = unit(np.stack([0 * n[:, 0], -n[:, 1], n[:, 0]], 1))
        if n[: len(n) // 2, 2].mean() < 0:
            n = -n
        D = np.repeat(n, len(U), 0)
        a, b = len(L), len(U)
        q = (np.arange(a - 1)[:, None] * b + np.arange(b - 1)).ravel()
        T = np.vstack([np.stack([q, q + 1, q + b], 1), np.stack([q + 1, q + b + 1, q + b], 1)])
        size = np.abs(G[:, 0])
        to = np.sign(G[:, 0]) * np.where(size > 0.014, 0.014 - 0.020 * (size - 0.014) / 0.106, size)
        Q = G.copy()
        Q[:, 0] = to
        W, WQ = turn(G, -(90 * k + 45)), turn(Q, -(90 * k + 45))
        c, w = paint(WQ, turn(D, -(90 * k + 45)))
        sure_ = smooth(w / 0.6)[:, None]
        c = c * sure_ + np.median(c[w > 0.5], 0) * (1 - sure_)
        patches.append((W, turn(D, -(90 * k + 45)), T, c, (WQ - W)[:, [0, 2]]))

    # الشراشيب الرفيعة من السطح المخمّن: بتروح
    e = np.vstack([SF[:, [0, 1]], SF[:, [1, 2]], SF[:, [2, 0]]])
    e = np.vstack([e, e[:, ::-1]])
    thick = ~gone
    for ring in range(11):
        near_ = np.ones(len(SV)) if ring < 5 else np.zeros(len(SV))
        (np.minimum if ring < 5 else np.maximum).at(near_, e[:, 0], thick[e[:, 1]].astype(float))
        thick = (thick & (near_ > 0.5)) if ring < 5 else (thick | (near_ > 0.5))
    gone |= (guess | (trust < 0.2)) & ~thick

    # الثابت: بنات بلا إيدين، وكل النافورة
    keep = ~gone[SF].any(1) & (SV[SF][:, :, 1].min(1) < 0.45) & (SV[SF][:, :, 1].max(1) > -1.0)
    faces = pieces_over(SF[keep], len(SV), 2500)
    side = np.round(np.degrees(np.arctan2(*SV[faces].mean(1)[:, [0, 2]].T)) / 90).astype(int) % 4
    heads = b''
    for i, (f, arms) in enumerate(figures):
        first = sum(len(t) for t in index) * 3
        t = faces[side == i]
        used, inv = np.unique(t, return_inverse=True)
        P, normal = turn(SV[used], f['angle']), turn(SN[used], f['angle'])
        neck = np.array(f['neck'], float)
        h = head_weight(P, neck)
        add(P, normal, inv.reshape(-1, 3), metal[used], (h > 0).astype(int), h, (h > 0.5).astype(float), trust=trust[used])
        for B, done in arms:
            for P, normal, T, c, j, w in done:
                add(P, normal, T, c, j, w)
        n = sum(len(t) for t in index) * 3 - first
        face = f['face']
        eyes = face['eyes']
        numbers = [*face['middle'], *face.get('right', [1, 0, 0]), *face.get('down', [0, 1, 0]), *face['mouth'], *eyes[0], *eyes[1], *face['eye'], 0]
        heads += struct.pack('<f4i', np.radians(f['angle']), f['free'], f['shut'], first, n)
        heads += np.concatenate([neck, *(B.ravel() for B, _ in arms), numbers]).astype('<f4').tobytes()
    still = sum(len(t) for t in index) * 3
    for W, D, T, c, source in patches:
        add(W, D, T, c, source=source)
    add(*lining(), np.full((RINGS * 48, 3), np.median(metal, 0) * 0.7), trust=np.zeros(RINGS * 48))
    # لضو اليوم: نقاط ثابتة بلون حديدها
    g = ~gone & (sure > 0.6) & (SV[:, 1] > -0.75) & (SV[:, 1] < 0.4) & (np.hypot(SV[:, 0], SV[:, 2]) > 0.2)
    grey = metal @ [0.299, 0.587, 0.114]
    pick = np.random.default_rng(1).permutation(np.flatnonzero(g & (grey > 12)))[:1600]
    lamps = np.column_stack([SV[pick], SN[pick], grey[pick]]).astype('<f4')
    a, t = np.concatenate(vertices), np.vstack(index)
    with open(out, 'wb') as f:
        f.write(b'STA1' + struct.pack('<4i', len(figures), len(lamps), len(a), t.size))
        f.write(heads + lamps.tobytes() + struct.pack('<2i', still, t.size - still))
        f.write(a.tobytes() + t.astype('<u4').tobytes())
    print('انحفظ', out, len(a), 'نقطة', len(t), 'مثلث', os.path.getsize(out) // 1024, 'KB')


RINGS = 6


def lining():
    """سقف غامق جوّا القبة، ورا كل إشي: إذا في فتحة بالمجسّم ما بتبيّن منها السما."""
    r, y = np.array([0.0, 0.12, 0.24, 0.34, 0.41, 0.44]), np.array([-0.60, -0.60, -0.59, -0.56, -0.52, -0.50])
    a = np.arange(48) * np.pi / 24
    P = np.stack([np.outer(r, np.cos(a)), np.repeat(y[:, None], 48, 1), np.outer(r, np.sin(a))], -1).reshape(-1, 3)
    q = np.array([[i * 48 + j, i * 48 + (j + 1) % 48] for i in range(RINGS - 1) for j in range(48)])
    T = np.vstack([np.stack([q[:, 0], q[:, 1], q[:, 0] + 48], 1), np.stack([q[:, 1], q[:, 1] + 48, q[:, 0] + 48], 1)])
    return P, np.tile([0.0, 1.0, 0.0], (len(P), 1)), T


def spread(C, sure, T):
    """اللي ما انشاف منيح بياخد لون جيرانه."""
    e = np.vstack([T[:, [0, 1]], T[:, [1, 2]], T[:, [2, 0]]])
    e = np.vstack([e, e[:, ::-1]])
    keep = smooth(sure / 0.5)[:, None]
    start = np.where(sure[:, None] > 0.05, C, np.median(C[sure > 0.5], 0))
    out = start.copy()
    n = np.bincount(e[:, 0], minlength=len(C))[:, None] + 1e-9
    for _ in range(150):
        near = np.stack([np.bincount(e[:, 0], out[e[:, 1], i], minlength=len(C)) for i in range(3)], 1) / n
        out = np.where(n > 0.5, start * keep + near * (1 - keep), start)
    return out


def islands(T, n):
    g = np.arange(n)
    e = np.vstack([T[:, [0, 1]], T[:, [1, 2]]])
    while True:
        low = np.minimum(g[e[:, 0]], g[e[:, 1]])
        new = g.copy()
        np.minimum.at(new, e[:, 0], low)
        np.minimum.at(new, e[:, 1], low)
        new = new[new]
        if (new == g).all():
            return g
        g = new


def pieces_over(T, n, least):
    """بلا القطع الصغيرة الطايرة لحالها."""
    g = islands(T, n)[T[:, 0]]
    return T[np.bincount(g, minlength=n)[g] >= least]


def biggest(P, T):
    """أكبر قطعة بس (بلا فتافيت طايرة)."""
    g = islands(T, len(P))
    u, n = np.unique(g, return_counts=True)
    keep = g == u[n.argmax()]
    index = np.cumsum(keep) - 1
    return P[keep], index[T[keep[T].all(1)]]


def head_weight(P, neck):
    """1 على الوجه، وبيخف على الرقبة لتحت وعلى الشعر لفوق (التاج ثابت)."""
    d = P - neck
    down = smooth((0.012 - d[:, 1]) / 0.042)
    top = smooth((d[:, 1] + 0.183) / 0.045)
    wide = np.hypot(d[:, 0] / 0.068, (d[:, 2] - 0.0) / 0.10)
    side = smooth((1.12 - wide) / 0.18)
    return down * top * side


# ---------------------------------------------------------------- للتعرّف

class Depth:
    """صورة العمق للمجسّم من أي كاميرا."""

    def __init__(self, V, F):
        import moderngl
        self.gl = moderngl
        self.c = moderngl.create_standalone_context()
        self.p = self.c.program(
            vertex_shader='''#version 330
in vec3 a; uniform mat4 m; out float z;
void main() { gl_Position = m * vec4(a, 1); z = gl_Position.w; }''',
            fragment_shader='''#version 330
in float z; out float o; void main() { o = z; }''')
        self.v = self.c.vertex_array(self.p, [(self.c.buffer(V.astype('f4').tobytes()), '3f', 'a')], self.c.buffer(F.astype('i4').tobytes()))

    def __call__(self, K, P, w, h):
        t = self.c.texture((w, h), 1, dtype='f4')
        f = self.c.framebuffer([t], self.c.depth_renderbuffer((w, h)))
        n, r = 0.1, 40
        proj = np.array([[2 * K[0] / w, 0, 2 * (K[2] + .5) / w - 1, 0], [0, 2 * K[1] / h, 2 * (K[3] + .5) / h - 1, 0],
                         [0, 0, (r + n) / (r - n), -2 * r * n / (r - n)], [0, 0, 1, 0]])
        self.p['m'] = tuple((proj @ np.vstack([P, [0, 0, 0, 1]])).T.astype('f4').ravel())
        f.use()
        self.c.enable(self.gl.DEPTH_TEST)
        self.c.clear(0, 0, 0, 0, 1)
        self.v.render()
        d = np.frombuffer(t.read(), 'f4').reshape(h, w).copy()  # صف 0 = فوق (y لتحت)
        f.release(), t.release()
        return d


def look(d, x, y):
    """العمق عند نقطة، إذا اللي حواليها على نفس السطح."""
    xi, yi = np.round(x).astype(int), np.round(y).astype(int)
    h, w = d.shape
    ok = (xi > 2) & (yi > 2) & (xi < w - 3) & (yi < h - 3)
    xi, yi = np.where(ok, xi, 3), np.where(ok, yi, 3)
    z = np.stack([d[yi + b, xi + a] for a, b in ((0, 0), (2, 0), (-2, 0), (0, 2), (0, -2))])
    return np.where(ok & (z.min(0) > 0) & (z.max(0) - z.min(0) < 0.03), z[0], 0)


LAYERS = ['skip1.1', *('block1.%d' % i for i in range(4)), *('block2.%d' % i for i in range(2)), *('block3.%d' % i for i in range(3)),
          *('block4.%d' % i for i in range(3)), *('block5.%d' % i for i in range(4)), *('block_fusion.%d' % i for i in range(3)),
          *('heatmap_head.%d' % i for i in range(3)), *('keypoint_head.%d' % i for i in range(4))]


def weights(pt, out):
    """أوزان XFeat (github.com/verlab/accelerated_features، رخصة Apache 2.0) بالترتيب اللي بتقراه eye.h."""
    import torch
    w = {k: v.numpy() for k, v in torch.load(pt, map_location='cpu', weights_only=True).items()}
    parts = []
    for n in LAYERS:
        if n + '.weight' in w:
            a, b = w[n + '.weight'], w[n + '.bias']
        else:  # التطبيع جزء من الأوزان نفسها
            k = 1 / np.sqrt(w[n + '.layer.1.running_var'] + 1e-5)
            a, b = w[n + '.layer.0.weight'] * k[:, None, None, None], -w[n + '.layer.1.running_mean'] * k
        parts += [a.ravel(), b.ravel()]
    np.concatenate(parts).astype('<f4').tofile(out)


def sides(shots, rec, images, depth, lib, net, frame, more=None, step=15, most=600):
    """اللي بتشوفه الشبكة من كل جهة، من قريب ومن بعيد: [(العين، النقاط، وين انشافت منه، الأوصاف)]."""
    import ctypes as C
    R, o, s = frame
    chosen = []
    for a in range(0, 360, step):
        for near in (True, False):
            g = [t for t in shots if abs((t[2] - a + 180) % 360 - 180) <= 8 and (t[3] < 3.4) == near]
            if g:
                t = min(g, key=lambda t: abs((t[2] - a + 180) % 360 - 180))
                if not any(t is c for c in chosen):
                    chosen.append(t)
    out, todo = [], []
    for i, e, angle, far in chosen:
        img = cv2.imread(os.path.join(images, i.name), 0)
        cam = rec.cameras[i.camera_id]
        f, cx, cy, k1 = cam.params if len(cam.params) == 4 else (*cam.params[:1], *cam.params[-2:], 0)
        q = img.shape[1] / cam.width
        A = np.array([[f * q, 0, cx * q - 0.5], [0, f * q, cy * q - 0.5], [0, 0, 1.0]])
        T = i.cam_from_world().matrix()
        todo.append((i.name, img, A, k1, np.column_stack([T[:, :3] @ R.T, (T[:, :3] @ o + T[:, 3]) * s])))
    # صور من أيام وإضاءة ثانية: x.jpg وجنبها x.npz فيه K (fx fy cx cy) وP (3x4، بالمتر من نص النافورة)
    for n in sorted(os.listdir(more)) if more else []:
        if n.endswith('.npz'):
            z = np.load(os.path.join(more, n))
            fx, fy, cx, cy = z['K']
            todo.append((n, cv2.imread(os.path.join(more, n[:-4] + '.jpg'), 0), np.array([[fx, 0, cx], [0, fy, cy], [0, 0, 1.0]]), 0.0, z['P']))
    for name, img, A, k1, P in todo:
        e = -P[:, :3].T @ P[:, 3]
        angle, far, f = np.degrees(np.arctan2(e[0], e[2])) % 360, np.hypot(e[0], e[2]), A[0, 0]
        down = P[:, :3] @ np.array([0, 1.0, 0])
        turn = int(round(-np.degrees(np.arctan2(down[0], down[1])) / 90)) % 4  # الشبكة بدها الصورة واقفة
        row = []
        for tall in (1100, 620, 350):  # طول النافورة بالصورة
            g = tall / (f / far * 2.3)
            if g > 1.05:
                continue
            w, h = int(img.shape[1] * g), int(img.shape[0] * g)
            K = np.array([f * g, f * g, (A[0, 2] + 0.5) * g - 0.5, (A[1, 2] + 0.5) * g - 0.5])
            soft = cv2.GaussianBlur(img, (0, 0), 0.45 / g) if g < 1 else img
            mx, my = cv2.initUndistortRectifyMap(A, np.array([k1, 0, 0, 0.0]), None, np.array([[K[0], 0, K[2]], [0, K[1], K[3]], [0, 0, 1]]), (w, h), cv2.CV_32FC1)
            up = np.ascontiguousarray(np.rot90(cv2.remap(soft, mx, my, cv2.INTER_LINEAR), turn))
            at, de = np.zeros((2500, 2), np.float32), np.zeros((2500, 64), np.float32)
            n = lib.wv_look(net.ctypes.data_as(C.POINTER(C.c_float)), up.ctypes.data_as(C.POINTER(C.c_uint8)), up.shape[1], up.shape[0], up.shape[1], 2500,
                            at.ctypes.data_as(C.POINTER(C.c_float)), de.ctypes.data_as(C.POINTER(C.c_float)))
            x, y = at[:n].astype(float).T
            x, y = {0: (x, y), 1: (w - 1 - y, x), 2: (w - 1 - x, h - 1 - y), 3: (y, h - 1 - x)}[turn]
            zz = look(depth(K, P, w, h), x, y)
            X = (np.stack([(x - K[2]) / K[0] * zz, (y - K[3]) / K[1] * zz, zz], 1) - P[:, 3]) @ P[:, :3]
            ok = np.flatnonzero((zz > 0) & (X[:, 1] < 1.1))
            if len(ok) > most:
                ok = np.random.default_rng(len(out)).permutation(ok)[:most]
            out.append((e, X[ok], unit(e - X[ok]), np.clip(np.round(de[ok] * 127), -127, 127).astype(np.int8)))
            row.append(len(ok))
        print('%3d° %.1f م  %s  للشبكة %s' % (angle, far, name, row))
    return out


def views(work, sparse, images, dll, net, out, more=None, size=560):
    import ctypes as C
    import pycolmap
    size = int(size)
    lib = C.CDLL(dll)
    u8, fp = C.POINTER(C.c_uint8), C.POINTER(C.c_float)
    lib.wv_features.argtypes = [u8, C.c_int, C.c_int, C.c_int, C.c_int, C.c_int, fp, u8]
    lib.wv_look.argtypes = [fp, u8, C.c_int, C.c_int, C.c_int, C.c_int, fp, fp]
    net = np.fromfile(net, '<f4')
    assert len(net) == lib.wv_look(None, None, 0, 0, 0, 0, None, None), 'مش ملف الأوزان'
    z = np.load(os.path.join(work, 'frame.npz'))
    R, o, s = z['R'], z['o'], float(z['s'])
    m = read_ply(os.path.join(work, 'small.ply'))
    V = columns(m['vertex'], 'x', 'y', 'z').astype(float)
    F = m['face']
    N = normals(V, F)
    depth = Depth(V, F)
    rec = pycolmap.Reconstruction(sparse)

    # كل صورة: من وين متصوّرة، وقديش واضحة
    shots = []
    for i in rec.images.values():
        e = R @ (i.projection_center() - o) * s
        path = os.path.join(images, i.name)
        if not os.path.exists(path):
            continue
        shots.append([i, e, np.degrees(np.arctan2(e[0], e[2])) % 360, np.hypot(e[0], e[2])])
    chosen = []
    step = 20
    for a in range(0, 360, step):
        for near in (True, False):
            g = [t for t in shots if abs((t[2] - a + 180) % 360 - 180) <= step / 2 and (t[3] < 3.4) == near]
            best = None
            for t in g:
                img = cv2.imread(os.path.join(images, t[0].name), 0)
                k = 800 / max(img.shape)
                sharp = cv2.Laplacian(cv2.resize(img, None, fx=k, fy=k, interpolation=cv2.INTER_AREA), cv2.CV_32F).var()
                off = abs((t[2] - a + 180) % 360 - 180)
                if best is None or sharp * (1 - off / 40) > best[0]:
                    best = (sharp * (1 - off / 40), t, img)
            if best:
                chosen.append((a, near, best[1], best[2]))
    print('صور', len(chosen), 'من', len(shots))

    head, places, faces, descs, points, surface = [], [], [], [], [], []
    for vi, (a, near, t, img) in enumerate(chosen):
        i = t[0]
        cam = rec.cameras[i.camera_id]
        f, cx, cy, k1 = cam.params if len(cam.params) == 4 else (*cam.params[:1], *cam.params[-2:], 0)
        q = img.shape[1] / cam.width
        A = np.array([[f * q, 0, cx * q - 0.5], [0, f * q, cy * q - 0.5], [0, 0, 1.0]])
        T = i.cam_from_world().matrix()
        P = np.column_stack([T[:, :3] @ R.T, (T[:, :3] @ o + T[:, 3]) * s])
        # النافورة بس، مش كل الصورة
        box = np.array([[x, y, zz] for x in (-.62, .62) for y in (-1.45, 1.05) for zz in (-.62, .62)])
        c = box @ P[:, :3].T + P[:, 3]
        uv = c[:, :2] / c[:, 2:] * f * q + A[:2, 2]
        lo = np.maximum(np.floor(uv.min(0)), 0)
        hi = np.minimum(np.ceil(uv.max(0)), [img.shape[1], img.shape[0]])
        g = size / max(img.shape) * (1.0 if near else 1.25)  # البعيدة بتنحفظ أدق شوي
        w, h = (np.round((hi - lo) * g)).astype(int)
        if min(w, h) < 100:
            continue
        K = np.array([f * q * g, f * q * g, (A[0, 2] + 0.5 - lo[0]) * g - 0.5, (A[1, 2] + 0.5 - lo[1]) * g - 0.5])
        soft = cv2.GaussianBlur(img, (0, 0), 0.45 / g)
        mx, my = cv2.initUndistortRectifyMap(A, np.array([k1, 0, 0, 0.0]), None, np.array([[K[0], 0, K[2]], [0, K[1], K[3]], [0, 0, 1]]), (int(w), int(h)), cv2.CV_32FC1)
        small = cv2.remap(soft, mx, my, cv2.INTER_LINEAR)
        d = depth(K, P, int(w), int(h))
        eye = -P[:, :3].T @ P[:, 3]
        def lift(x, y):
            zz = look(d, x, y)
            c = np.stack([(x - K[2]) / K[0] * zz, (y - K[3]) / K[1] * zz, zz], 1)
            return (c - P[:, 3]) @ P[:, :3], zz > 0
        # تفاصيل للبحث: من هاي الجهة
        kp, de = np.zeros((900, 4), np.float32), np.zeros((900, 128), np.uint8)
        small = np.ascontiguousarray(small)
        n = lib.wv_features(small.ctypes.data_as(u8), int(w), int(h), int(w), 0, 900, kp.ctypes.data_as(fp), de.ctypes.data_as(u8))
        X, ok = lift(kp[:n, 0].astype(float), kp[:n, 1].astype(float))
        ok &= X[:, 1] < 1.1
        places.append(X[ok]), faces.append(unit(eye - X[ok])), descs.append(de[:n][ok])
        # ومن بعيد: نفس الصورة أصغر، عشان اللي واقف على 5-6 متر
        for part, most in ((0.5, 420), (0.3, 200)):
            if near:
                break
            tiny = np.ascontiguousarray(cv2.resize(small, None, fx=part, fy=part, interpolation=cv2.INTER_AREA))
            n = lib.wv_features(tiny.ctypes.data_as(u8), tiny.shape[1], tiny.shape[0], tiny.shape[1], 0, most, kp.ctypes.data_as(fp), de.ctypes.data_as(u8))
            X, ok = lift((kp[:n, 0].astype(float) + 0.5) / part - 0.5, (kp[:n, 1].astype(float) + 0.5) / part - 0.5)
            ok &= X[:, 1] < 1.1
            places.append(X[ok]), faces.append(unit(eye - X[ok])), descs.append(de[:n][ok])
        # ونقاط لملاحقتها فريم بفريم
        L = []
        for lv in range(3):
            im = cv2.resize(small, None, fx=0.5**lv, fy=0.5**lv, interpolation=cv2.INTER_AREA)
            for x, y in cv2.goodFeaturesToTrack(im, 260 >> lv, 0.004, 6, blockSize=7)[:, 0]:
                L.append(((x + 0.5) * 2**lv - 0.5, (y + 0.5) * 2**lv - 0.5))
        L = np.array(L, float)
        X, ok = lift(L[:, 0], L[:, 1])
        X = X[ok]
        ni, _ = Near(V)(X, 24)
        M = unit(N[ni].sum(1))
        ok = ((eye - X) * M).sum(1) > 0.3 * np.linalg.norm(eye - X, axis=1)
        order = np.random.default_rng(vi).permutation(ok.sum())
        points.append((X[ok][order], M[ok][order], len(head)))
        # وكل السطح اللي باين من هون: منه بيختار التطبيق شو يلاحق بضو اليوم
        gx, gy = (v.ravel().astype(float) for v in np.meshgrid(np.arange(4, w - 4, 7), np.arange(4, h - 4, 7)))
        S, ok = lift(gx + np.random.default_rng(vi).uniform(-3, 3, len(gx)), gy + np.random.default_rng(vi + 99).uniform(-3, 3, len(gy)))
        S = S[ok & (S[:, 1] < 1.1)]
        M = unit(N[Near(V)(S, 24)[0]].sum(1))
        ok = ((eye - S) * M).sum(1) > 0.25 * np.linalg.norm(eye - S, axis=1)
        surface.append((S[ok], M[ok], len(head)))
        head.append(struct.pack('<2i16f', w, h, *K, *P.ravel()) + small.tobytes())
        print('%3d° %s %.1f م  %s  %dx%d  تفاصيل %d  نقاط %d' % (a, 'قريب' if near else 'بعيد', t[3], i.name, w, h, len(places[-1]), len(X)))
    at, facing, desc = np.vstack(places), np.vstack(faces), np.vstack(descs)
    with open(out, 'wb') as f:
        f.write(b'WVM2' + struct.pack('<3i', len(head), len(at), sum(len(p[0]) for p in points)))
        for h in head:
            f.write(h)
        f.write(np.hstack([at, facing]).astype('<f4').tobytes())
        f.write(desc.tobytes())
        def spots(parts):
            for X, M, v in parts:
                a = np.zeros(len(X), np.dtype([('p', '<f4', 6), ('v', '<i4')]))
                a['p'], a['v'] = np.hstack([X, M]), v
                f.write(a.tobytes())
        spots(points)
        seen = sides(shots, rec, images, depth, lib, net, (R, o, s), more)
        f.write(struct.pack('<4i', sum(len(p[0]) for p in surface), len(seen), sum(len(t[1]) for t in seen), len(net)))
        spots(surface)
        for e, X, _, _ in seen:
            f.write(struct.pack('<i3f', len(X), *e))
        for _, X, M, _ in seen:
            f.write(np.hstack([X, M]).astype('<f4').tobytes())
        for t in seen:
            f.write(t[3].tobytes())
        f.write(net.tobytes())
    print('انحفظ', out, os.path.getsize(out) // 1024, 'KB')


if __name__ == '__main__':
    globals()[sys.argv[1]](*sys.argv[2:])
