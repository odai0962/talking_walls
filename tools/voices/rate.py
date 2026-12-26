"""Accent, naturalness (UTMOS, 1..5), pitch and the sounds really said, for every take. On the CPU, so it can run
next to record.py: it rates the takes as they land and stops when nothing new comes for five minutes.

    python tools/voices/rate.py t1
"""
import json, os, sys, time

import numpy as np
import soundfile as sf
import torch
import torchaudio
from omnivoice.eval.models.utmos import UTMOS22Strong
from transformers import AutoFeatureExtractor, AutoModelForAudioClassification, Wav2Vec2ForCTC

from common import MODELS, WORK, load, save, takes

torch.set_num_threads(int(os.environ.get('OMP_NUM_THREADS', '4')))
at = lambda *p: os.path.join(MODELS, *p)
hear = AutoFeatureExtractor.from_pretrained(at('dialect'))
accent = AutoModelForAudioClassification.from_pretrained(at('dialect')).eval()
natural = UTMOS22Strong()
natural.load_state_dict(torch.load(at('mos', 'utmos22_strong_step7459_v1.pt'), map_location='cpu', weights_only=True))
natural.eval()
sounds = Wav2Vec2ForCTC.from_pretrained(at('phon'), use_safetensors=False).eval()
with open(at('phon', 'vocab.json'), encoding='utf-8') as f:
    letters = {v: k for k, v in json.load(f).items()}


def phones(x):
    x = (x - x.mean()) / (x.std() + 1e-7)
    out, last, before = '', None, 0
    for t, k in enumerate(sounds(x[None]).logits[0].argmax(-1).tolist()):
        if k != last and letters[k] not in ('<pad>', '<s>', '</s>', '<unk>'):
            out += (' ' if t * .02 - before > .16 else '') + letters[k]
            before = t * .02
        last = k
    return out.strip()


def pitch(x, sr):
    f = torchaudio.functional.detect_pitch_frequency(torch.tensor(x, dtype=torch.float32)[None], sr, freq_low=70, freq_high=420)[0].numpy()
    e = np.array([np.sqrt((x[i:i + 480] ** 2).mean()) for i in range(0, len(x) - 480, 240)])
    n = min(len(f), len(e))
    v = f[:n][e[:n] > .25 * e.max()]
    return np.median(v), np.std(12 * np.log2(v / np.median(v)))


@torch.no_grad()
def rate(path):
    x, sr = sf.read(path)
    y = torchaudio.functional.resample(torch.tensor(x, dtype=torch.float32), sr, 16000)
    p = accent(**hear(y.numpy(), sampling_rate=16000, return_tensors='pt')).logits.softmax(-1)[0]
    hz, moves = pitch(x, sr)
    return dict(sec=round(len(x) / sr, 2), mos=round(float(natural(y[None], 16000)), 3), pitch=round(float(hz)), var=round(float(moves), 2),
                dia={accent.config.id2label[i][:4]: round(float(v), 3) for i, v in enumerate(p)}, ph=phones(y))


name = sys.argv[1]
folder, path = os.path.join(WORK, name), os.path.join(WORK, name + '.json')
rated, quiet = load(path), 0
while quiet < 38:
    todo = [k for k in takes(folder) if k not in rated]
    if not todo:
        quiet += 1
        time.sleep(8)
        continue
    quiet = 0
    for k in todo:
        rated[k] = rate(os.path.join(folder, k + '.wav'))
        if len(rated) % 10 == 0:
            save(path, rated)
    save(path, rated)
print('rated', len(rated))
