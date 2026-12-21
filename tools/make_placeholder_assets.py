"""يولّد صور الوجه الافتراضية (عيون، تم، إيد) وصور حيطان تجريبية للبيت.

الاستخدام (من مجلد المشروع):
    python tools/make_placeholder_assets.py

صور الوجه بتنحط بـ assets/face/ والحيطان التجريبية بـ assets/walls/.
الصور التجريبية مليانة أشكال وألوان عشان مكتبة الـ AR تلاقي فيها نقاط
مميزة كثير؛ اطبعها على ورقة A4 بالعرض أو افتحها على شاشة اللابتوب ووجّه
الموبايل عليها.
"""

from __future__ import annotations

import random
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = Path(__file__).resolve().parent.parent
FACE = ROOT / "assets" / "face"
WALLS = ROOT / "assets" / "walls"

OUTLINE = (35, 25, 20, 255)


def ellipse_with_outline(d: ImageDraw.ImageDraw, box, fill, width=14, outline=OUTLINE):
    x0, y0, x1, y1 = box
    d.ellipse(box, fill=outline)
    d.ellipse((x0 + width, y0 + width, x1 - width, y1 - width), fill=fill)


def make_eye(path: Path) -> None:
    s = 4  # رسم بدقة أعلى وبعدين تصغير عشان الحواف تطلع ناعمة
    img = Image.new("RGBA", (512 * s, 512 * s), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    ellipse_with_outline(d, (16 * s, 56 * s, 496 * s, 456 * s), (250, 248, 240, 255), 16 * s)
    cx, cy = 256 * s, 266 * s
    r = 118 * s
    d.ellipse((cx - r, cy - r, cx + r, cy + r), fill=(92, 58, 30, 255))
    r2 = 96 * s
    d.ellipse((cx - r2, cy - r2, cx + r2, cy + r2), fill=(122, 80, 40, 255))
    r3 = 56 * s
    d.ellipse((cx - r3, cy - r3, cx + r3, cy + r3), fill=(12, 10, 10, 255))
    d.ellipse((cx - 62 * s, cy - 72 * s, cx - 18 * s, cy - 28 * s), fill=(255, 255, 255, 235))
    d.ellipse((cx + 30 * s, cy + 30 * s, cx + 48 * s, cy + 48 * s), fill=(255, 255, 255, 200))
    img = img.resize((512, 512), Image.LANCZOS)
    img.save(path)


def make_mouth(path: Path) -> None:
    s = 4
    w, h = 512, 320
    img = Image.new("RGBA", (w * s, h * s), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    ellipse_with_outline(d, (10 * s, 10 * s, (w - 10) * s, (h - 10) * s), (150, 40, 45, 255), 18 * s)
    inner = (44 * s, 40 * s, (w - 44) * s, (h - 40) * s)
    d.ellipse(inner, fill=(40, 8, 12, 255))
    # أسنان فوق
    mask = Image.new("L", img.size, 0)
    ImageDraw.Draw(mask).ellipse(inner, fill=255)
    teeth = Image.new("RGBA", img.size, (0, 0, 0, 0))
    td = ImageDraw.Draw(teeth)
    td.rectangle((0, 0, w * s, 92 * s), fill=(245, 242, 230, 255))
    for i in range(1, 8):
        x = int((44 + i * (w - 88) / 8) * s)
        td.line((x, 40 * s, x, 92 * s), fill=(200, 195, 180, 255), width=3 * s)
    # لسان تحت
    td.ellipse((150 * s, 200 * s, 362 * s, 360 * s), fill=(214, 92, 100, 255))
    img.paste(teeth, (0, 0), Image.composite(teeth, Image.new("RGBA", img.size), mask).split()[3])
    img = img.resize((w, h), Image.LANCZOS)
    img.save(path)


def make_hand(path: Path) -> None:
    s = 4
    img = Image.new("RGBA", (512 * s, 512 * s), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    skin = (224, 172, 120, 255)
    o = 14 * s

    def rr(box, radius, fill):
        d.rounded_rectangle(box, radius=radius, fill=fill)

    # إيد بتأشّر للجنب: السبابة ممدودة لليسار (ناحية الدقن) والباقي مسكّرين.
    # إصبع لفوق ممنوع، بيطلع شكله إشارة مسيئة.
    palm = (230 * s, 170 * s, 470 * s, 410 * s)
    thumb = (250 * s, 110 * s, 370 * s, 215 * s)
    finger = (40 * s, 190 * s, 310 * s, 268 * s)
    curled = [(190 * s, 255 * s, 300 * s, 318 * s), (198 * s, 305 * s, 300 * s, 365 * s), (206 * s, 352 * s, 300 * s, 408 * s)]
    parts = [(palm, 80 * s), (thumb, 50 * s), (finger, 38 * s)] + [(c, 30 * s) for c in curled]
    for box, rad in parts:
        rr(box, rad, OUTLINE)
    for box, rad in parts:
        x0, y0, x1, y1 = box
        rr((x0 + o, y0 + o, x1 - o, y1 - o), max(rad - o, 4), skin)
    # ظفر على راس السبابة
    d.rounded_rectangle((56 * s, 204 * s, 110 * s, 254 * s), radius=18 * s, fill=(245, 214, 190, 255))
    img = img.resize((512, 512), Image.LANCZOS)
    img.save(path)


def make_test_wall(path: Path, seed: int, label: str, base: tuple[int, int, int]) -> None:
    rnd = random.Random(seed)
    w, h = 1600, 1000
    img = Image.new("RGB", (w, h), base)
    d = ImageDraw.Draw(img)
    for _ in range(900):
        kind = rnd.random()
        color = tuple(rnd.randint(0, 255) for _ in range(3))
        x, y = rnd.randint(-40, w), rnd.randint(-40, h)
        size = rnd.randint(8, 140)
        if kind < 0.35:
            d.ellipse((x, y, x + size, y + rnd.randint(8, 140)), fill=color, outline=(0, 0, 0), width=2)
        elif kind < 0.6:
            d.rectangle((x, y, x + size, y + rnd.randint(8, 100)), fill=color)
        elif kind < 0.85:
            pts = [(x + rnd.randint(-size, size), y + rnd.randint(-size, size)) for _ in range(rnd.randint(3, 6))]
            d.polygon(pts, fill=color, outline=(0, 0, 0))
        else:
            d.line((x, y, x + rnd.randint(-300, 300), y + rnd.randint(-300, 300)), fill=color, width=rnd.randint(3, 12))
    img = img.filter(ImageFilter.SMOOTH)
    d = ImageDraw.Draw(img)
    try:
        font = ImageFont.truetype("arialbd.ttf", 64)
    except OSError:
        font = ImageFont.load_default()
    d.rectangle((24, 24, 24 + 40 * len(label) + 40, 120), fill=(255, 255, 255))
    d.text((44, 34), label, fill=(0, 0, 0), font=font)
    img.save(path, quality=92)


def main() -> int:
    FACE.mkdir(parents=True, exist_ok=True)
    WALLS.mkdir(parents=True, exist_ok=True)
    make_eye(FACE / "eye.png")
    make_mouth(FACE / "mouth.png")
    make_hand(FACE / "hand.png")
    make_test_wall(WALLS / "test_ghazal.jpg", 11, "TEST 1: GHAZAL", (230, 200, 150))
    make_test_wall(WALLS / "test_abu_hassan.jpg", 22, "TEST 2: ABU HASSAN", (150, 190, 220))
    make_test_wall(WALLS / "test_fountain.jpg", 33, "TEST 3: FOUNTAIN", (170, 220, 170))
    print("done")
    return 0


if __name__ == "__main__":
    sys.exit(main())
