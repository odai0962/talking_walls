"""بيجهّز رسمة عشان تطلع 3D من الحيط: من صورة وحدة بيعمل ملف العمق (.relief).

الاستعمال:
    python tools/prepare_wall.py abu_husam --depth-model da2s.onnx --debug abu_debug.jpg

بيقرأ assets/walls/abu_husam.jpg و tools/walls/abu_husam.json، وبيطلّع
assets/walls/abu_husam.relief. ملف الـ json فيه (كله نسبة من الصورة 0..1):
  outline     حدود الشخص، نقطة نقطة (إذا مش موجود بينحسب لحاله، بس الرسم بالإيد أدق)
  head        الراس: x, y, rx, ry
  wall        أماكن حيط فاضي: [x0, y0, x1, y1]
  openBottom  الشخص مقصوص من تحت (كتاف)
وللرسمات الكبيرة اللي عليها شبابيك وأسلاك (مثل mannequin.json)، اختياري:
  crop        وين الشخص: [x0, y0, x1, y1]. العمق بينحسب من هالقطعة بس
  plain       تنعيم الصورة قبل العمق (بكسل على صورة 900)، إذا الوجه كله نقشات
  body        ارتفاع الجسم تحت الراس (0..1)، بدل اللي بيقدّره النموذج
  least       أقل ارتفاع لأي جزء من الشخص بعيد عن طرفه (0..1)
  keep        شبابيك جنب الشخص بالزبط: ما بنعبّي فوقهم لون حيط أبداً (قائمة مضلّعات)
  flush       خطوط لازم تضل لازقة بالحيط: [{line: [[x, y], ...], r: لأي بُعد}]
  avoid       أماكن ما بناخد منها لون الحيط (أسلاك، شبابيك): قائمة مضلّعات
  cables      أسلاك نازلة قدّام الشخص: [{left, right: خطوط من فوق لتحت، shift, paint: [dx, dy]}].
              وهو طالع بيصير قدّامهم: دهانه مكانهم بينأخد من جنبهم (على بُعد paint، وبلاها
              معكوس من يمين right)، والحيط اللي وراه بتضل فيه الأسلاك (من مكان مكشوف على بُعد shift)
  tubes       أجزاء مدوّرة مثل الذراع والياقة: [{line, r: العرض, h: [أول الخط, آخره]}]
وللرسمات المبسّطة اللي النموذج ما بيفهمها (مثل shemagh.json)، بننحتها بإيدنا بدل النموذج:
  layers      طبقات فوق بعض: [{poly: [[x, y], ...], h: الارتفاع 0..1, r: قديش طرفها مدوّر}]
  bumps       نتوءات على خط: [{line: [[x, y], ...], r: العرض, h: [أول الخط, آخره]}] (سالب = حفرة)

الصورة لازم تكون مستوية (مصوّرة من قدّام الحيط بالزبط)، ونفسها صورة المرجع.

شو بيعمل:
  1. عمق: نموذج Depth-Anything-V2-small (Apache-2.0) بيقدّر العمق، وبنطرح منه
     الحيط نفسه (مستوى)، فبيضل بس اللي "طالع" من الحيط.
  2. قناع: وين الشخص ووين الحيط (من outline، أو GrabCut من العمق والألوان).
  3. تعبئة: لكل نقطة ورا الشخص، من وين ناخد لون الحيط من الكاميرا الحية
     (انعكاس حوالين حد الرسمة)، عشان اللي بينكشف وراه يبيّن حيط حقيقي.
  4. ظل خفيف عالحيط، ووزن الراس (عشان الراس يتحرك لحاله مع الرقبة).

النموذج: https://huggingface.co/onnx-community/depth-anything-v2-small
بده: pip install numpy opencv-python onnxruntime

صيغة الملف (little endian):
  "TWR1" (أو "TWR2" إذا في cables) | u16 nx, ny | u16 mw, mh
  u16 depth[ny*nx]          0..65535 = 0..1 (الارتفاع الحقيقي من walls.json)
  i16 fillU[ny*nx], fillV   /65535 = إزاحة كنسبة من الصورة
  u8  head[ny*nx], shadow   /255
  i8  light[ny*nx]          /127
  i16 mendU[ny*nx], mendV   /65535، وu8 mend /255 (TWR2 بس): الدهان مكان السلك من وين بينأخد، وقديش
  u8  mask[mh*mw]           255 = الشخص، 128 = الحيط اللي وراه مباشرة (بيتعبّى)، 0 = الحيط زي ما هو
"""
import argparse
import json
import os
import struct
import sys

import cv2
import numpy as np


def run_depth(model, im, width):
    import onnxruntime as ort

    s = ort.InferenceSession(model, providers=['CPUExecutionProvider'])
    h, w = im.shape[:2]
    width = round(width / 14) * 14
    height = round(width * h / w / 14) * 14
    x = cv2.resize(im, (width, height), interpolation=cv2.INTER_AREA)[:, :, ::-1] / 255.0
    x = ((x - [0.485, 0.456, 0.406]) / [0.229, 0.224, 0.225]).transpose(2, 0, 1)[None].astype('f4')
    d = s.run(None, {s.get_inputs()[0].name: x})[0].squeeze()
    return cv2.resize(d, (w, h), interpolation=cv2.INTER_CUBIC).astype('f4')


def wall_boxes(boxes, w, h):
    bg = np.zeros((h, w), bool)
    xx, yy = np.arange(w, dtype='f4') / w, np.arange(h, dtype='f4') / h
    for x0, y0, x1, y1 in boxes:
        bg[(yy >= y0) & (yy <= y1), :] |= (xx >= x0) & (xx <= x1)
    return bg


def polygons(polys, w, h):
    m = np.zeros((h, w), 'u1')
    for p in polys:
        cv2.fillPoly(m, [np.round(np.float32(p) * [w, h]).astype('i4')], 1)
    return m


def off_wall(d, bg):
    """العمق ناقص مستوى الحيط. المستوى بينحسب من أماكن فيها حيط بس."""
    h, w = d.shape
    yy, xx = np.mgrid[0:h, 0:w].astype('f4')
    xx, yy = xx / w, yy / h
    a = np.c_[xx[bg], yy[bg], np.ones(bg.sum())]
    keep = np.ones(len(a), bool)
    for _ in range(4):
        p = np.linalg.lstsq(a[keep], d[bg][keep], rcond=None)[0]
        e = np.abs(a @ p - d[bg])
        keep = e <= max(np.percentile(e, 80), 1e-6)
    r = d - (p[0] * xx + p[1] * yy + p[2])
    r = r / np.percentile(r, 99.7)
    print('بقايا الحيط بعد الطرح: %.3f' % float(np.std(r[bg])))
    return np.clip(r, 0, 1.05).astype('f4')


def person_mask(im, r, bg, sure, maybe):
    """قناع الشخص على صورة أصغر (أسرع)، ناعم على الأطراف."""
    h, w = r.shape
    k = 900 / max(h, w)
    small = cv2.resize(im, None, fx=k, fy=k, interpolation=cv2.INTER_AREA)
    rs = cv2.resize(r, (small.shape[1], small.shape[0]), interpolation=cv2.INTER_AREA)
    bs = cv2.resize(bg.astype('u1'), (small.shape[1], small.shape[0]), interpolation=cv2.INTER_NEAREST) > 0
    m = np.full(rs.shape, cv2.GC_PR_BGD, np.uint8)
    m[rs > maybe] = cv2.GC_PR_FGD
    m[rs > sure] = cv2.GC_FGD
    m[bs | (rs < maybe * 0.35)] = cv2.GC_BGD
    cv2.grabCut(small, m, None, np.zeros((1, 65)), np.zeros((1, 65)), 6, cv2.GC_INIT_WITH_MASK)
    hard = ((m == 1) | (m == 3)).astype('u1')
    hard = cv2.morphologyEx(hard, cv2.MORPH_OPEN, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (9, 9)))
    _, lab, st, _ = cv2.connectedComponentsWithStats(hard)
    hard = (lab == 1 + st[1:, 4].argmax()).astype('u1')
    hard = cv2.morphologyEx(hard, cv2.MORPH_CLOSE, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (31, 31)))
    inv = 1 - hard
    _, lab, st, _ = cv2.connectedComponentsWithStats(inv)
    for i in range(1, len(st)):  # الثقوب جوّا الشخص
        x, y, ww, hh, area = st[i]
        if x > 0 and y > 0 and x + ww < hard.shape[1] and y + hh < hard.shape[0]:
            hard[lab == i] = 1
    # حد ناعم ومستقر بدل حد مسنّن
    f = cv2.GaussianBlur(hard.astype('f4'), (0, 0), 3.0)
    return (f > 0.5).astype('u1')


def outline_mask(points, w, h):
    """قناع من حدود مرسومة بالإيد، بخط منحني بدل زوايا."""
    k = 900 / max(h, w)
    mw, mh = round(w * k), round(h * k)
    m = np.zeros((mh * 4, mw * 4), 'u1')
    cv2.fillPoly(m, [np.round(np.float32(points) * [mw * 4, mh * 4]).astype('i4')], 255)
    m = cv2.copyMakeBorder(m, 0, 80, 0, 0, cv2.BORDER_REPLICATE)
    m = cv2.GaussianBlur(m, (0, 0), 14)[:mh * 4]
    return (cv2.resize(m, (mw, mh), interpolation=cv2.INTER_AREA) > 135).astype('u1')


def smoothstep(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def cropped_depth(im, hard, spec, args):
    """رسمة كبيرة على بناية: العمق من القطعة اللي فيها الشخص بس، والجسم ارتفاعه ثابت."""
    h, w = im.shape[:2]
    x0, y0, x1, y1 = (round(a * b) for a, b in zip(spec['crop'], (w, h, w, h)))
    soft = cv2.GaussianBlur(im, (0, 0), spec['plain'] * max(w, h) / 900) if spec.get('plain') else im
    d = run_depth(args.depth_model, soft[y0:y1, x0:x1], args.width)
    big = cv2.resize(hard, (w, h), interpolation=cv2.INTER_NEAREST)
    busy = cv2.dilate(big | polygons(spec.get('avoid', []), w, h), np.ones((25, 25), 'u1'))
    r = np.zeros((h, w), 'f4')
    r[y0:y1, x0:x1] = off_wall(d, busy[y0:y1, x0:x1] == 0)
    inside = r[(big > 0) & (head_weight(spec, w, h) > 0.9)]
    r = np.clip(r / np.percentile(inside, 99.5), 0, 1.05)
    if 'body' in spec:
        k = cv2.GaussianBlur(head_weight(spec, w, h), (0, 0), 0.03 * w)
        # الكتاف والصدر مدوّرين: عالي بالنص وبينزل بالراحة عند الأطراف
        t = np.clip(cv2.distanceTransform(cv2.copyMakeBorder(big, 1, 1, 1, 1, cv2.BORDER_CONSTANT), cv2.DIST_L2, 5)[1:-1, 1:-1] / (0.16 * w), 0, 1)
        r = r * k + spec['body'] * (0.45 + 0.55 * np.sqrt(1 - (1 - t) ** 2)) * (1 - k)
    if 'least' in spec:
        # الشعر الغامق بيطلع بنموذج العمق كإنه من الحيط: ولا جزء من الراس بيضل لازق
        r = np.maximum(r, spec['least'] * np.sqrt(1 - (1 - t) ** 2) * (big > 0))
    if spec.get('tubes'):
        sw, sh = hard.shape[1], hard.shape[0]
        r = r + cv2.resize(ridges(spec['tubes'], sw, sh), (w, h), interpolation=cv2.INTER_CUBIC)
    return r.astype('f4')


def sculpted(spec, w, h):
    """العمق بالنحت: كل طبقة وسادة إلها ارتفاع، وفوقها نتوءات (أنف، حواجب، شنب)."""
    k = 900 / max(w, h)
    sw, sh = round(w * k), round(h * k)
    r = np.zeros((sh, sw), 'f4')
    for p in spec['layers']:
        m = np.zeros((sh * 4, sw * 4), 'u1')
        cv2.fillPoly(m, [np.round(np.float32(p['poly']) * [sw * 4, sh * 4]).astype('i4')], 255)
        soft = cv2.GaussianBlur(cv2.resize(m, (sw, sh), interpolation=cv2.INTER_AREA).astype('f4') / 255, (0, 0), 2)
        # الطبقة بتكمّل برا الصورة إذا لازقة بحدها
        pad = cv2.copyMakeBorder((soft > 0.5).astype('u1'), 1, 1, 1, 1, cv2.BORDER_REPLICATE)
        t = np.clip(cv2.distanceTransform(pad, cv2.DIST_L2, 5)[1:-1, 1:-1] / (p['r'] * sw), 0, 1)
        top = p['h'] * (0.55 + 0.45 * np.sqrt(1 - (1 - t) ** 2))
        r = r * (1 - soft) + cv2.GaussianBlur(top, (0, 0), 2) * soft
    r += ridges(spec.get('bumps', []), sw, sh)
    return cv2.resize(np.clip(r, 0, 1.05), (w, h), interpolation=cv2.INTER_CUBIC).astype('f4')


def head_weight(spec, w, h):
    """الراس: بيضاوي حوالين الوجه، وبيخف عند الرقبة."""
    yy, xx = np.mgrid[0:h, 0:w].astype('f4')
    hx, hy, rx, ry = spec['head']
    e = np.sqrt((((xx + 0.5) / w - hx) / rx) ** 2 + (((yy + 0.5) / h - hy) / ry) ** 2)
    return (1 - smoothstep(0.95, 1.25, e)).astype('f4')


def lift_map(spec, w, h):
    """1 = بيطلع براحته، 0 = لازق بالحيط (جنب أسلاك أو شباك)."""
    lift = np.ones((h, w), 'f4')
    if not spec.get('flush'):
        return lift
    for f in spec['flush']:
        m = np.ones((h, w), 'u1')
        line = np.clip(np.round(np.float32(f['line']) * [w, h]), 0, [w - 1, h - 1]).astype('i4')
        cv2.polylines(m, [line], False, 0)
        lift *= smoothstep(0, f['r'] * w, cv2.distanceTransform(m, cv2.DIST_L2, 5))
    return cv2.GaussianBlur(lift, (0, 0), 3)


def cable_maps(spec, w, h, row):
    """مكان الأسلاك: من وين الشخص بياخد دهانه (إزاحة، ووزن)، ومن وين الحيط بياخد أسلاكه."""
    yy, xx = np.mgrid[0:h, 0:w].astype('f4') + 0.5
    to, mend, wires = np.zeros((h, w, 2), 'f4'), np.zeros((h, w), 'f4'), []
    for c in spec.get('cables', []):
        lx, rx = (np.interp(yy[:, 0] / h, [p[1] for p in c[k]], [p[0] for p in c[k]])[:, None] * w for k in ('left', 'right'))
        rows = ((yy >= c['left'][0][1] * h) & (yy <= c['left'][-1][1] * h))
        here = rows & (xx < rx + 0.02 * w)
        if 'paint' in c:
            to[here] = c['paint']
        else:
            to[here] = np.stack([2 * np.maximum(rx - xx, 0) / w, np.zeros_like(xx)], -1)[here]
        mend = np.maximum(mend, np.where(rows, smoothstep(lx - 0.012 * w, lx, xx) * (1 - smoothstep(rx, rx + 0.012 * w, xx)), 0))
        wires.append((rows & (xx > lx - 0.004 * w) & (xx < rx + 0.004 * w), c['shift'][0] * w, c['shift'][1] * h))
    # وين المصدر بيتغيّر فجأة بين جزئين، الشبكة بتمرّق على كل اللي بينهم بصف واحد وبيطلع خط غريب: هون بنترك السلك
    for a, b in zip(spec.get('cables', []), spec.get('cables', [])[1:]):
        if a['left'][-1][1] == b['left'][0][1]:
            mend = mend * np.clip(np.abs(yy - b['left'][0][1] * h) / row - 1, 0, 1)
    return to, mend.astype('f4'), wires


def ridges(lines, w, h):
    """ارتفاع خط عريض ومدوّر، ممكن يعلى أو يوطى على طوله."""
    r = np.zeros((h, w), 'f4')
    yy, xx = np.mgrid[0:h, 0:w].astype('f4') + 0.5
    for b in lines:
        pts = np.float32(b['line']) * [w, h]
        seg = np.linalg.norm(np.diff(pts, axis=0), axis=1)
        run = np.r_[0, np.cumsum(seg)] / max(seg.sum(), 1e-6)
        best, along = np.full((h, w), 1e9, 'f4'), np.zeros((h, w), 'f4')
        for i in range(len(seg)):
            d = pts[i + 1] - pts[i]
            t = np.clip(((xx - pts[i][0]) * d[0] + (yy - pts[i][1]) * d[1]) / max(float(d @ d), 1e-6), 0, 1)
            e = np.hypot(xx - pts[i][0] - t * d[0], yy - pts[i][1] - t * d[1])
            near = e < best
            best = np.where(near, e, best)
            along = np.where(near, run[i] + t * (run[i + 1] - run[i]), along)
        amount = b['h'][0] + (b['h'][1] - b['h'][0]) * cv2.GaussianBlur(along, (0, 0), 4)
        r += amount * np.exp(-0.5 * (best / (b['r'] * w * 0.55)) ** 2)
    return r


def build(r, hard, spec, args):
    mh, mw = hard.shape
    aspect = mw / mh
    rs = cv2.resize(r, (mw, mh), interpolation=cv2.INTER_AREA)
    yy, xx = np.mgrid[0:mh, 0:mw].astype('f4')
    u, v = (xx + 0.5) / mw, (yy + 0.5) / mh

    # الرسمة بتطلع لحد آخر الصورة من تحت: هناك بنرجّعها للحيط شوي شوي
    pad = cv2.copyMakeBorder(hard, 1, 0 if spec.get('openBottom') else 1, 1, 1, cv2.BORDER_CONSTANT)
    dist = cv2.distanceTransform(pad, cv2.DIST_L2, 5)[1:1 + mh, 1:1 + mw]
    inside = hard > 0

    # العمق: ناعم جوّا، ومدوّر على الأطراف مثل راس حقيقي
    base = cv2.bilateralFilter(np.where(inside, rs, 0).astype('f4'), 0, 0.10, 7)
    w_in = cv2.GaussianBlur(hard.astype('f4'), (0, 0), args.smooth)
    base = cv2.GaussianBlur(base * hard, (0, 0), args.smooth) / np.maximum(w_in, 1e-3)
    radius = args.round * mw
    t = np.clip(dist / radius, 0, 1)
    edge = args.edge + (1 - args.edge) * np.sqrt(np.clip(1 - (1 - t) ** 2, 0, 1))
    depth = np.where(inside, np.clip(base, 0, 1) * edge, 0).astype('f4')
    form = depth
    if spec.get('openBottom'):
        depth = depth * (1 - smoothstep(1 - args.bottom, 1.0, v))
    lift = lift_map(spec, mw, mh)
    depth = depth * lift
    # برا الشخص بناخد عمق أقرب نقطة جوّاه، عشان الحد ينقصّ بالقناع مش بمثلثات ممطوطة
    outside = (1 - hard).astype('u1')
    _, lab = cv2.distanceTransformWithLabels(outside, cv2.DIST_L2, 5, labelType=cv2.DIST_LABEL_PIXEL)
    flat = np.zeros(lab.max() + 1, 'f4')
    flat[lab[inside]] = depth[inside]
    depth = np.where(inside, depth, flat[lab]).astype('f4')
    depth = cv2.GaussianBlur(depth, (0, 0), 2.0)

    # التعبئة: انعكاس حوالين حد أوسع شوي من الشخص، فما بيضل طرف منه عالحيط
    grow = max(3, round(args.grow * mw))
    big = cv2.dilate(hard, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (2 * grow + 1, 2 * grow + 1)))
    mend_to, mend, wires = cable_maps(spec, mw, mh, mh / round((args.grid - 1) / aspect))
    busy = big | polygons(spec.get('avoid', []), mw, mh)
    _, lab = cv2.distanceTransformWithLabels(busy, cv2.DIST_L2, 5, labelType=cv2.DIST_LABEL_PIXEL)
    free = busy == 0
    px = np.zeros(lab.max() + 1, 'f4')
    py = np.zeros(lab.max() + 1, 'f4')
    px[lab[free]], py[lab[free]] = xx[free], yy[free]
    nx_, ny_ = px[lab] - xx, py[lab] - yy
    off = np.zeros((mh, mw, 2), 'f4')
    done = free.copy()
    for s in (2.0, 1.8, 1.6, 1.4, 1.2, 1.08):
        qx, qy = xx + nx_ * s, yy + ny_ * s
        ok = (qx >= 0) & (qx < mw - 1) & (qy >= 0) & (qy < mh - 1)
        hit = np.zeros_like(done)
        hit[ok] = free[qy[ok].astype(int), qx[ok].astype(int)]
        take = hit & ~done
        off[take] = np.stack([nx_ * s, ny_ * s], -1)[take]
        done |= take
    off[~done] = np.stack([nx_, ny_], -1)[~done] * 1.02
    ww = cv2.GaussianBlur(big.astype('f4'), (0, 0), 5)[..., None]
    off = cv2.GaussianBlur(off * big[..., None], (0, 0), 5) / np.maximum(ww, 1e-3)
    for at, dx, dy in wires:
        off[at] = dx, dy

    # ظل ناعم ورا الشخص، نازل لتحت شوي (الضو من فوق)
    sh = cv2.GaussianBlur(hard * lift, (0, 0), 0.022 * mw)
    sh = cv2.warpAffine(sh, np.float32([[1, 0, 0.006 * mw], [0, 1, 0.012 * mw]]), (mw, mh), borderMode=cv2.BORDER_REPLICATE)
    fade = smoothstep(0, 0.05, np.minimum(np.minimum(u, 1 - u), np.minimum(v, 1 - v)))
    shadow = np.clip(sh * 1.25, 0, 1) * fade

    head = cv2.GaussianBlur(head_weight(spec, mw, mh), (0, 0), 6)

    # إضاءة خفيفة من شكل السطح (من فوق وعالشمال)، بالنسبة للحيط المستوي
    w_in = np.maximum(cv2.GaussianBlur(hard.astype('f4'), (0, 0), 5), 1e-2)
    g = cv2.GaussianBlur(form * hard, (0, 0), 5) / w_in * args.light_height * mw
    n = np.stack([-cv2.Sobel(g, cv2.CV_32F, 1, 0) / 8, -cv2.Sobel(g, cv2.CV_32F, 0, 1) / 8, np.ones_like(g)], -1)
    n /= np.linalg.norm(n, axis=-1, keepdims=True)
    sun = np.float32([-0.35, -0.55, 0.76])
    sun /= np.linalg.norm(sun)
    light = np.clip((n @ sun - sun[2]) * 1.6, -1, 1) * cv2.GaussianBlur(hard.astype('f4'), (0, 0), 3) * lift

    gx = args.grid
    gy = round((gx - 1) / aspect) + 1
    su = np.linspace(0, 1, gx, dtype='f4') * mw - 0.5
    sv = np.linspace(0, 1, gy, dtype='f4') * mh - 0.5
    mapx, mapy = np.meshgrid(su, sv)

    def grid(a):
        return cv2.remap(a.astype('f4'), mapx, mapy, cv2.INTER_LINEAR, borderMode=cv2.BORDER_REPLICATE)

    # إطار الشباك اللي لازق فيها بيضل مثل ما هو
    big = np.where(polygons(spec.get('keep', []), mw, mh) > 0, hard, big)
    soft = 0.5 * sum(np.clip(cv2.GaussianBlur(a.astype('f4'), (0, 0), args.feather), 0, 1) for a in (hard, big))
    return {
        'nx': gx, 'ny': gy, 'mw': mw, 'mh': mh,
        'depth': grid(depth), 'fillU': grid(off[..., 0]) / mw, 'fillV': grid(off[..., 1]) / mh,
        'head': grid(head), 'shadow': grid(shadow), 'light': grid(light), 'mask': soft,
        **({'mendU': grid(mend_to[..., 0]), 'mendV': grid(mend_to[..., 1]), 'mend': grid(mend)} if spec.get('cables') else {}),
        'debug': (depth, off, shadow, light, head),
    }


def save(path, d):
    def q(a, k, t):
        i = np.iinfo(t)
        return np.clip(np.round(a * k), i.min, i.max).astype(t).tobytes()

    with open(path, 'wb') as f:
        f.write((b'TWR2' if 'mend' in d else b'TWR1') + struct.pack('<4H', d['nx'], d['ny'], d['mw'], d['mh']))
        f.write(q(d['depth'], 65535, '<u2') + q(d['fillU'], 65535, '<i2') + q(d['fillV'], 65535, '<i2'))
        f.write(q(d['head'], 255, 'u1') + q(d['shadow'], 255, 'u1') + q(d['light'], 127, 'i1'))
        if 'mend' in d:
            f.write(q(d['mendU'], 65535, '<i2') + q(d['mendV'], 65535, '<i2') + q(d['mend'], 255, 'u1'))
        f.write(q(d['mask'], 255, 'u1'))


def debug_sheet(path, im, d):
    depth, off, shadow, light, head = d['debug']
    mh, mw = depth.shape
    s = cv2.resize(im, (mw, mh), interpolation=cv2.INTER_AREA)
    m = np.clip(2 * d['mask'] - 1, 0, 1)[..., None]
    fill = (np.clip(2 * d['mask'], 0, 1) * smoothstep(0.06, 0.22, depth))[..., None]
    yy, xx = np.mgrid[0:mh, 0:mw].astype('f4')
    plate = cv2.remap(s, xx + off[..., 0], yy + off[..., 1], cv2.INTER_LINEAR)
    plate = (s * (1 - fill) + plate * fill).astype('u1')
    cut = (s * m + np.float32([255, 0, 255]) * (1 - m)).astype('u1')
    gray = lambda a: cv2.cvtColor((np.clip(a, 0, 1) * 255).astype('u1'), cv2.COLOR_GRAY2BGR)
    dep = cv2.applyColorMap((np.clip(depth, 0, 1) * 255).astype('u1'), cv2.COLORMAP_INFERNO)
    rows = [np.hstack([s, cut, plate]), np.hstack([dep, gray(light * 0.5 + 0.5), gray(0.5 * head + 0.5 * shadow)])]
    out = np.vstack(rows)
    k = 2100 / out.shape[1]
    cv2.imwrite(path, cv2.resize(out, None, fx=k, fy=k, interpolation=cv2.INTER_AREA))


def main():
    sys.stdout.reconfigure(encoding="utf-8")
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('wall', help='اسم الحيط: assets/walls/<الاسم>.jpg و tools/walls/<الاسم>.json')
    ap.add_argument('--depth-model', help='ملف Depth-Anything-V2-small بصيغة onnx (مش لازم مع layers)')
    ap.add_argument('--sure', type=float, default=0.55, help='بلا outline: عمق أكيد شخص')
    ap.add_argument('--maybe', type=float, default=0.25, help='بلا outline: عمق ممكن شخص')
    ap.add_argument('--grid', type=int, default=161)
    ap.add_argument('--width', type=int, default=714, help='عرض الصورة اللي بتدخل نموذج العمق')
    ap.add_argument('--smooth', type=float, default=5, help='تنعيم العمق (بكسل على صورة 900)')
    ap.add_argument('--round', type=float, default=0.05, help='قديش الأطراف مدوّرة')
    ap.add_argument('--edge', type=float, default=0.45, help='ارتفاع الحد بالنسبة للي جنبه')
    ap.add_argument('--grow', type=float, default=0.012)
    ap.add_argument('--feather', type=float, default=1.6)
    ap.add_argument('--bottom', type=float, default=0.16, help='قديش من تحت بيرجع للحيط')
    ap.add_argument('--light-height', type=float, default=0.14)
    ap.add_argument('--debug')
    args = ap.parse_args()

    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    image = os.path.join(root, 'assets', 'walls', args.wall + '.jpg')
    with open(os.path.join(root, 'tools', 'walls', args.wall + '.json'), encoding='utf-8') as f:
        spec = json.load(f)
    im = cv2.imdecode(np.fromfile(image, np.uint8), cv2.IMREAD_COLOR)
    h, w = im.shape[:2]
    hard = outline_mask(spec['outline'], w, h) if 'outline' in spec else None
    if 'layers' not in spec and not args.depth_model:
        ap.error('لازم --depth-model لهاي الرسمة')
    if 'layers' in spec:
        r = sculpted(spec, w, h)
    elif 'crop' in spec:
        r = cropped_depth(im, hard, spec, args)
    else:
        bg = wall_boxes(spec['wall'], w, h)
        r = off_wall(run_depth(args.depth_model, im, args.width), bg)
        if hard is None:
            hard = person_mask(im, r, bg, args.sure, args.maybe)
    d = build(r, hard, spec, args)
    out = image[:-4] + '.relief'
    save(out, d)
    if args.debug:
        debug_sheet(args.debug, im, d)
    print('انحفظ %s  (شبكة %dx%d، قناع %dx%d)' % (out, d['nx'], d['ny'], d['mw'], d['mh']))


if __name__ == '__main__':
    main()
