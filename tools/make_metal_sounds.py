"""صوت الحديد لما البنت تفلّت القبّة (let_go) وترجع تمسكها (hold). معمولين بالحساب، فما إلهم حقوق لحدا.

    python tools/make_metal_sounds.py
"""
import os
import wave

import numpy as np

RATE = 24000
OUT = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), 'assets', 'voice')
rng = np.random.default_rng(4)


def ring(hit, modes):
    """الحديد بيرن: كل نغمة بتخفت لحالها."""
    n = len(hit)
    t = np.arange(n) / RATE
    out = np.zeros(n)
    for f, decay, level in modes:
        k = np.exp(-t / decay) * np.sin(2 * np.pi * f * t)
        size = 1 << int(np.ceil(np.log2(2 * n)))
        out += level * np.fft.irfft(np.fft.rfft(hit, size) * np.fft.rfft(k, size), size)[:n]
    return out


def save(name, x, peak):
    fade = int(0.02 * RATE)
    x = x.copy()
    x[-fade:] *= np.linspace(1, 0, fade)
    x *= peak / np.abs(x).max()
    with wave.open(os.path.join(OUT, name), 'wb') as f:
        f.setnchannels(1), f.setsampwidth(2), f.setframerate(RATE)
        f.writeframes((x * 32767).astype('<i2').tobytes())
    print(name, round(len(x) / RATE, 2), 's')


# تفليت: احتكاك خفيف بيسرّع، زي مفصلة قديمة، وبعده رنّة ناعمة
n = int(0.75 * RATE)
hit = np.zeros(n)
at = 0.01
while at < 0.34:
    k = at / 0.34
    hit[int(at * RATE)] += (0.35 + 0.65 * np.sin(np.pi * k)) * rng.uniform(0.6, 1.0)
    at += rng.uniform(0.85, 1.15) / (55 + 90 * k)
hit[int(0.345 * RATE)] += 1.6
save('let_go.wav', ring(hit, [(312, 0.030, 1.0), (743, 0.045, 0.8), (1289, 0.05, 0.5), (2130, 0.06, 0.22), (3410, 0.05, 0.08)]), 0.13)

# مسك: دقّة إيد حديد على حجر القبّة
n = int(0.6 * RATE)
hit = np.zeros(n)
m = int(0.004 * RATE)
hit[200:200 + m] = np.hanning(m)
hit[200 + int(0.045 * RATE):200 + int(0.045 * RATE) + m] = 0.35 * np.hanning(m)
save('hold.wav', ring(hit, [(188, 0.05, 1.0), (421, 0.09, 0.9), (968, 0.12, 0.45), (1735, 0.10, 0.2), (2890, 0.07, 0.07)]), 0.17)
