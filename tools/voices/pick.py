"""Chooses the best take of every sentence, and lists the sentences that still need another one.

    python tools/voices/pick.py t1 t2 ...            only looks, and writes work/weak.json
    python tools/voices/pick.py --write t1 t2 ...    also puts the best takes in assets/voice/said/
"""
import os, re, sys
from concurrent.futures import ProcessPoolExecutor

import numpy as np
import soundfile as sf

from adpcm import encode
from common import REAL, SAID, VOICES, WORK, load, recorded, said, save
from master import master


# the listener writes some words the way books do, or as digits: not a mistake
SAME = [('على ال', 'عال'), ('هذا', 'هاد'), ('هلأ', 'هلق'), ('اثنين', 'تنين'), ('ثلاثة', 'تلاتة'), ('هالساعة', 'هسع'), ('هالسع', 'هسع'), ('9-1-1', 'تسعة واحد واحد'), ('ظ', 'ض'), ('ذ', 'د'), ('ث', 'ت'), ('Snarf', 'سنارف'), ('Colectivo Tlatoa', 'كوليكتيفو تلاتوا')]


NUMBERS = {'2024': 'ألفين وأربعة وعشرين', '2016': 'ألفين وستعش', '1872': 'ألف وتمنمية واتنين وسبعين', '9000': 'تسعة آلاف', '6000': 'ستة آلاف', '2000': 'ألفين', '1300': 'ألف وتلتمية', '911': 'تسعة واحد واحد',
           '150': 'مية وخمسين', '100': 'مية', '89': 'تسعة وتمانين', '50': 'خمسين', '25': 'خمسة وعشرين', '20': 'عشرين', '13': 'تلاتعش', '11': 'احداعش', '9': 'تسعة', '6': 'ستة', '5': 'خمسة', '3': 'تلاتة', '2': 'تنين', '1': 'واحد'}


def plain(t):
    t = re.sub(r'[\u064b-\u0652\u0670\u0640]', '', t)
    t = re.sub(r'\d+', lambda m: NUMBERS.get(m[0], m[0]), t).replace('الـ ', 'ال')
    for a, b in SAME:
        t = t.replace(a, b)
    t = re.sub('[أإآٱ]', 'ا', t).replace('ى', 'ي').replace('ة', 'ه').replace('ؤ', 'و').replace('ئ', 'ي').replace('گ', 'ق')
    return re.sub(r'[^\u0621-\u064a0-9]', '', t)


def misheard(a, b):
    """Share of the letters a listener gets wrong."""
    a, b = plain(a), plain(b)
    row = list(range(len(b) + 1))
    for i, x in enumerate(a, 1):
        new = [i]
        for j, y in enumerate(b, 1):
            new.append(min(row[j] + 1, new[-1] + 1, row[j - 1] + (x != y)))
        row = new
    return row[-1] / max(1, len(a))


# how the sound model writes each letter, enough to find a place in the sentence
SOUNDS = {'ب': 'bpv', 'ت': 'tθʃ', 'ط': 'tθ', 'ث': 'θts', 'د': 'd', 'ض': 'dð', 'ذ': 'ðd', 'ظ': 'ðd', 'ج': 'ʒɟ', 'ح': 'ħhx', 'خ': 'xχħ', 'ر': 'rɹɾ', 'ز': 'zs', 'س': 'sʃ', 'ص': 'sʃ',
          'ش': 'ʃs', 'ف': 'fv', 'ك': 'kc', 'ل': 'lɫn', 'م': 'mb', 'ن': 'nml', 'ه': 'hħ'}


# a listener must never hear one of these where nobody wrote it
RUDE = re.compile('نيك|نيج|كسك|كسم|كساخ|شرمو|عرص|منيو|زبي|زبك|زبر|طيز|خرا|قحب|لواط|شاذ|يلعن|كلب|حمار')


def rude(text, heard):
    # the ends of a word next to the start of another count too: that is how it is heard
    a, b = (re.sub('[^\u0621-\u064a]', '', re.sub('[\u064b-\u0652]', '', t)) for t in (text, heard))
    return any(m.group() not in a for m in RUDE.finditer(b))


def qaf(text, ph):
    """Is a qaf really said as q? The sound model writes ain and ghain as q too, so only between its own two neighbours."""
    ph = re.sub(r'[\sːˤ\[\].]', '', ph)
    for word in re.findall('[\u0621-\u064a]*ق[\u0621-\u064a]*', re.sub('[\u064b-\u0652]', '', text)):
        if any(w in word for w in ('تطبيق', 'رقام', 'قناعة')):  # everybody says these with q
            continue
        i = word.index('ق')
        before = next((c for c in reversed(word[:i]) if c in SOUNDS), None)
        after = next((c for c in word[i + 1:] if c in SOUNDS), None)
        if before and after and not set(word[word.rindex(before, 0, i):word.index(after, i)]) & set('عغ'):
            if re.search(f'[{SOUNDS[before]}][^{SOUNDS[before]}bdfhklmnrstzʃʒħθð]{{0,3}}q[^bdfhklmnrstzʃʒħθð]{{0,3}}[{SOUNDS[after]}]', ph):
                return True
    return False


def fall(path):
    """How long the voice takes to die away at the end, ms. A voice cut in the middle of its last sound stops at once."""
    x, sr = sf.read(path)
    n = sr // 100
    m = len(x) // n
    e = np.convolve(20 * np.log10(np.sqrt((x[:m * n].reshape(m, n) ** 2).mean(1)) + 1e-6), np.ones(3) / 3, 'same')[::-1]
    loud = np.percentile(e, 95)
    return 10 * int(np.argmax(e > loud - 12) - np.argmax(e > loud - 40))


def write(job):
    out, path, studio = job
    x, sr = sf.read(path)
    with open(out, 'wb') as f:
        f.write(encode(master(x, sr, studio), sr))


def main():
    names = [a for a in sys.argv[1:] if a != '--write']
    want = said()
    takes = {k: [] for k in want}
    for n in names:
        rated, heard, like = (load(os.path.join(WORK, n + end)) for end in ('.json', '.heard.json', '.like.json'))
        for k, r in rated.items():
            if k in takes:
                takes[k].append(dict(r, take=n, wrong=misheard(want[k]['text'], heard[k]) if k in heard else None, heard=heard.get(k), like=like.get(k)))
    flat = [(k, r) for k, T in takes.items() for r in T]
    with ProcessPoolExecutor(6) as pool:
        for (k, r), ms in zip(flat, pool.map(fall, [os.path.join(WORK, r['take'], k + '.wav') for k, r in flat], chunksize=32)):
            r['fall'] = ms
    # what is usual for each voice
    usual = {}
    for v in VOICES:
        L = [(r['pitch'], len(want[k]['text']) / r['sec'], r['mos'], r['like'] or 0) for k, T in takes.items() if want[k]['voice'] == v for r in T]
        if L:
            usual[v] = [np.median(c) for c in zip(*L)] + [np.std([c[1] for c in L])]

    def judge(k, r):
        v = want[k]['voice']
        hz, pace, mos, same, spread = usual[v]
        accent = r['dia'].get('Leva', 0) + (r['dia'].get('Peni', 0) + r['dia'].get('Gulf', 0) if v == 'bedu' else 0)
        if v in REAL: accent = .8  # it is his own accent, whatever the model calls it
        faults = []
        if r['wrong'] is not None and r['wrong'] > .11: faults.append(f"words {r['wrong']:.2f}")
        less = max(0, same - (r['like'] or same))
        if less > .15: faults.append(f"not the voice {r['like']:.2f}")
        if r['mos'] < mos - .6: faults.append(f"mos {r['mos']:.2f}")
        if accent < .5 and r['sec'] > 2.5: faults.append(f'accent {accent:.2f}')
        if abs(12 * np.log2(r['pitch'] / hz)) > 4: faults.append(f"pitch {r['pitch']}")
        if abs(len(want[k]['text']) / r['sec'] - pace) > 3 * spread: faults.append(f"pace {len(want[k]['text']) / r['sec']:.0f}")
        if qaf(want[k]['text'], r['ph']): faults.append('qaf')
        bad = rude(want[k]['text'], r['heard'] or '')
        if bad: faults.append('rude')
        # these letters stop short by themselves
        if r['fall'] < (30 if plain(want[k]['text'])[-1] in 'بتطدضكقءج' else 60): faults.append('cut')
        return r['mos'] - mos + min(accent, .8) - 6 * max(0, (r['wrong'] or 0) - .03) - 4 * max(0, less - .05) - .5 * len(faults) - 9 * bad, faults

    best, weak, q = {}, [], []
    mine = load(os.path.join(WORK, 'choose.json'))  # {sentence: take}, chosen by a person
    for k, T in takes.items():
        if not T:
            weak.append(k)
            continue
        (score, faults), r = max(((judge(k, r), r) for r in T), key=lambda t: (t[1]['take'] == mine.get(k), t[0][0]))
        best[k] = r
        if faults:
            weak.append(k)
            if 'qaf' in faults:
                q.append(k)
            print(f"{want[k]['voice']:6} {len(T)} takes, {', '.join(faults)}: {want[k]['text'][:70]}" + (f"\n         heard: {r['heard'][:90]}" if r['heard'] and r['wrong'] > .11 else ''))
    for v in usual:
        R = [r for k, r in best.items() if want[k]['voice'] == v]
        W = [r['wrong'] for r in R if r['wrong'] is not None]
        print(f"{v:6} {len(R)} sentences, mos {np.mean([r['mos'] for r in R]):.2f}, letters misheard {np.mean(W) if W else float('nan'):.3f}, weak {sum(want[k]['voice'] == v for k in weak)}")
    print(len(best), 'of', len(want), 'have a take;', len(weak), 'to record again')
    save(os.path.join(WORK, 'weak.json'), weak)
    save(os.path.join(WORK, 'qaf.json'), q)
    chosen, inside = {k: r['take'] for k, r in best.items()}, os.path.join(WORK, 'written.json')
    save(os.path.join(WORK, 'best.json'), chosen)
    if '--write' in sys.argv:
        os.makedirs(SAID, exist_ok=True)
        with ProcessPoolExecutor(4) as pool:
            old = load(inside)  # what the app has already does not have to be made again
            new = [k for k in best if old.get(k) != chosen[k] or not os.path.exists(recorded(k, want[k]['voice']))]
            list(pool.map(write, [(recorded(k, want[k]['voice']), os.path.join(WORK, chosen[k], k + '.wav'), want[k]['voice'] not in REAL) for k in new], chunksize=8))
            save(inside, chosen)
        extra = [n for n in os.listdir(SAID) if n.endswith('.wav') and n[:-4] not in want]
        size = sum(os.path.getsize(os.path.join(SAID, n)) for n in os.listdir(SAID))
        print(len(new), 'written,', round(size / 1e6, 1), 'MB;', len(extra), 'files no sentence needs any more:', ' '.join(extra[:20]))


if __name__ == '__main__':
    main()
