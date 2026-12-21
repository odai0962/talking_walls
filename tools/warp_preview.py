"""بيوريك كيف الرسمة رح ترمش وتحكي، من الأرقام اللي بملف الحيطان.

الاستعمال:
    python tools/warp_preview.py abu_hassan
    python tools/warp_preview.py ghazal --out ghazal_preview.png

بيطلع صورة فيها 4 لقطات: الوجه عادي، نص رمشة ونص فتحة تم، رمشة كاملة
وتم مفتوح لآخره، وعيون بتطلّع على جنب. إذا الجفن نازل على مكان غلط أو التم
بينفتح بنص الخد، عدّل x و y و w و h بملف walls.json وجرّب كمان مرة.

نفس المعادلات اللي بالتطبيق (WarpRenderer بأندرويد وArWallView بآيفون).
بده: pip install pillow numpy
"""
import argparse
import json
import os

import numpy as np
from PIL import Image, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
WALLS = os.path.join(ROOT, 'assets', 'walls')


def eye_src(u, v, cx, cy, w, h, blink, gx, gy):
    a, c = w / 2, h / 2
    dx = (u - cx) / a
    k = np.sqrt(np.clip(1 - dx * dx, 0, 1))
    top, lid, bottom = cy - 2.6 * c, cy - c, cy + c
    lo = lid + 1.9 * c * blink * k
    sv = v.copy()
    m1 = (v >= top) & (v < lo)
    sv = np.where(m1, top + (v - top) * (lid - top) / np.maximum(lo - top, 1e-9), sv)
    m2 = (v >= lo) & (v <= bottom)
    sv = np.where(m2, lid + (v - lo) * (bottom - lid) / np.maximum(bottom - lo, 1e-9), sv)
    r = np.sqrt(dx * dx + ((v - cy) / c) ** 2)
    f = np.clip(1 - r, 0, 1)
    f = f * f * (3 - 2 * f)
    return u - gx * 0.22 * a * f, sv - gy * 0.15 * c * f, np.ones_like(u)


def mouth_src(u, v, cx, cy, w, h, m):
    a = w / 2
    up, down = 1.2 * h, 3.0 * h
    dx = (u - cx) / (1.15 * a)
    k = np.where(np.abs(dx) < 1, 0.5 * (1 + np.cos(np.pi * np.clip(dx, -1, 1))), 0)
    d = m * h * k
    e = 0.25 * d
    su, sv, shade = u.copy(), v.copy(), np.ones_like(u)
    upper = (v >= cy - up) & (v < cy - e)
    sv = np.where(upper, (cy - up) + (v - (cy - up)) * up / np.maximum(up - e, 1e-9), sv)
    gap = (v >= cy - e) & (v < cy + d)
    su = np.where(gap, cx + (u - cx) * 0.15, su)
    sv = np.where(gap, cy, sv)
    g = np.clip((v - (cy - e)) / np.maximum(d + e, 1e-9), 0, 1)
    shade = np.where(gap, 0.42 - 0.22 * np.sin(np.pi * g), shade)
    lower = (v >= cy + d) & (v <= cy + down)
    sv = np.where(lower, cy + (v - cy - d) * down / np.maximum(down - d, 1e-9), sv)
    return su, sv, shade


def render(img, parts, blink, mouth, gx, gy):
    arr = np.asarray(img).astype(np.float32)
    hgt, wid = arr.shape[:2]
    vv, uu = np.mgrid[0:hgt, 0:wid].astype(np.float32)
    u, v = (uu + 0.5) / wid, (vv + 0.5) / hgt
    su, sv, shade = u.copy(), v.copy(), np.ones_like(u)
    for p in parts:
        x, y, w, h = p['x'], p['y'], p['w'], p['h']
        if p['kind'] == 'eye':
            a, c = w / 2, h / 2
            reg = (np.abs(u - x) <= 1.5 * a) & (v >= y - 2.6 * c) & (v <= y + 1.6 * c)
            s1, s2, sh = eye_src(u, v, x, y, w, h, blink, gx, gy)
        else:
            reg = (np.abs(u - x) <= 1.35 * w / 2) & (v >= y - 1.2 * h) & (v <= y + 3.0 * h)
            s1, s2, sh = mouth_src(u, v, x, y, w, h, mouth)
        su, sv, shade = np.where(reg, s1, su), np.where(reg, s2, sv), np.where(reg, sh, shade)
    sx = np.clip((su * wid - 0.5).round().astype(int), 0, wid - 1)
    sy = np.clip((sv * hgt - 0.5).round().astype(int), 0, hgt - 1)
    out = arr[sy, sx] * shade[..., None]
    return Image.fromarray(np.clip(out, 0, 255).astype(np.uint8))


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('wall', help='id الحيط من walls.json')
    ap.add_argument('--out', default=None, help='اسم الصورة اللي بتطلع')
    args = ap.parse_args()

    cfg = json.load(open(os.path.join(WALLS, 'walls.json'), encoding='utf-8'))
    wall = next((w for w in cfg['walls'] if w['id'] == args.wall), None)
    if wall is None:
        raise SystemExit('ما في حيط اسمه ' + args.wall)
    face = wall.get('face', {})
    if face.get('style') != 'warp':
        raise SystemExit('هاد الحيط مش من نوع warp')
    ref = wall['referenceImages'][0]
    ref = ref['file'] if isinstance(ref, dict) else ref
    img = Image.open(os.path.join(WALLS, ref)).convert('RGB')
    aspect = img.width / img.height
    parts = []
    for key, kind in (('leftEye', 'eye'), ('rightEye', 'eye'), ('mouth', 'mouth')):
        p = face.get(key)
        if not p:
            continue
        h = p.get('h', p['w'] * aspect * (0.5 if kind == 'eye' else 0.33))
        parts.append({'kind': kind, 'x': p['x'], 'y': p['y'], 'w': p['w'], 'h': h})

    # نقصّ حوالين الوجه عشان التفاصيل تبيّن
    us = [p['x'] for p in parts]
    vs = [p['y'] for p in parts]
    span = max(max(us) - min(us), max(vs) - min(vs), 0.1)
    box = (max(0, min(us) - 0.6 * span), max(0, min(vs) - 0.6 * span),
           min(1, max(us) + 0.6 * span), min(1, max(vs) + 0.8 * span))
    crop = tuple(int(b * s) for b, s in zip(box, (img.width, img.height, img.width, img.height)))

    frames = []
    for label, b, m, gx in (('عادي', 0, 0, 0), ('نص', 0.5, 0.5, 0), ('رمشة + تم مفتوح', 1, 1, 0), ('بطلّع عجنب', 0, 0.3, 0.9)):
        f = render(img, parts, b, m, gx, 0).crop(crop)
        f.thumbnail((600, 600))
        frames.append(f)
    sheet = Image.new('RGB', (sum(f.width for f in frames) + 10 * (len(frames) - 1), max(f.height for f in frames)), 'white')
    x = 0
    for f in frames:
        sheet.paste(f, (x, 0))
        x += f.width + 10
    out = args.out or f'{args.wall}_preview.png'
    sheet.save(out)
    print('انحفظت:', out)


if __name__ == '__main__':
    main()
