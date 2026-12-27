"""Records sentences in the voices of samples/ (designed voices, nobody real), and in Abu Hussam's own voice, with
his consent, from TW_VOICES/private/. About 4 s each on a 6 GB card, twice that for Abu Hussam.

    python tools/voices/record.py t1              every sentence the app has no file for
    python tools/voices/record.py t2 weak.json    only these (a list of names, from pick.py)

A take that exists is skipped, so it can be stopped and started again. Another folder name = other takes.
"""
import os, re, sys, time

import numpy as np
import soundfile as sf
import torch
import omnivoice.models.omnivoice as om
from omnivoice import OmniVoice

from common import MODELS, REAL, VOICES, WORK, cool, load, recorded, said, sample, spell

name, only = sys.argv[1], sys.argv[2] if len(sys.argv) > 2 else None
out = os.path.join(WORK, name)
os.makedirs(out, exist_ok=True)
want = said()
ids = load(os.path.join(WORK, only)) if only else [k for k in want if not os.path.exists(recorded(k, want[k]['voice']))]
soft = set(load(os.path.join(WORK, 'qaf.json')) if only and os.path.exists(os.path.join(WORK, 'qaf.json')) else [])  # from pick.py
ids = [k for k in ids if k in want and not os.path.exists(os.path.join(out, k + '.wav'))]
ids.sort(key=lambda k: (VOICES.index(want[k]['voice']), len(want[k]['text'])))
print(len(ids), 'to do', flush=True)
if not ids:
    sys.exit()

model = OmniVoice.from_pretrained(os.path.join(MODELS, 'lahgtna2'), device_map='cuda:0', dtype=torch.float32)
forward = model.forward


def split(input_ids, audio_mask, attention_mask):
    """The unconditional half is much shorter: run it alone, not padded to the length of text + sample."""
    n = len(input_ids) // 2
    u = int(audio_mask[n:].sum(1).max())
    a = forward(input_ids=input_ids[:n], audio_mask=audio_mask[:n], attention_mask=attention_mask[:n]).logits
    b = forward(input_ids=input_ids[n:, :, :u], audio_mask=audio_mask[n:, :u], attention_mask=attention_mask[n:, :, :u, :u]).logits
    both = type('Out', (), {})()
    both.logits = torch.zeros((2 * n,) + a.shape[1:], device=a.device)
    both.logits[:n], both.logits[n:, :, :u] = a, b
    return both


model.forward = split
# The voice is often still going when the time is up, and the end of the last word is lost. So the last moments
# are written as silence before anything else is: every sentence has to come to its own end before them.
TAIL = int(os.environ.get('TW_TAIL', 7))  # 25 a second
quiet = {}
estimate, predict = model._estimate_target_tokens, model._predict_tokens_with_scoring
model._estimate_target_tokens = lambda *a, **k: estimate(*a, **k) + TAIL


def ending(c, u, config):
    tokens, sure = predict(c, u, config)
    if TAIL:
        tokens[..., -TAIL:], sure[..., -TAIL:] = quiet['now'], 1e5
    return tokens, sure


model._predict_tokens_with_scoring = ending
prompts = {}
for v in sorted({want[k]['voice'] for k in ids}):
    wav, kept = os.path.join(sample(v), v + '.wav'), os.path.join(WORK, 'prompts', v + '.pt')
    os.makedirs(os.path.dirname(kept), exist_ok=True)
    if not os.path.exists(kept) or os.path.getmtime(kept) < os.path.getmtime(wav):
        with open(wav[:-4] + '.txt', encoding='utf-8') as f:
            model.create_voice_clone_prompt(wav, f.read().strip()).save(kept)
    prompts[v] = om.VoiceClonePrompt.load(kept)
    x, rate = sf.read(wav, dtype='float32')
    still = np.random.default_rng(1).normal(0, 3e-4, 24000).astype('f4')
    x = np.concatenate([np.interp(np.arange(int(len(x) * 24000 / rate)) * rate / 24000, np.arange(len(x)), x).astype('f4'), still])
    with torch.inference_mode():
        codes = model.audio_tokenizer.encode(torch.from_numpy(x)[None, None].to(model.audio_tokenizer.device)).audio_codes[0]
    quiet[v] = codes[None, :, -TAIL - 5:-5] if TAIL else None
    torch.cuda.empty_cache()


def pieces(text):
    """A long story in one breath comes out tired: a few sentences at a time, like a person who stops for air."""
    out = ['']
    for s in re.split(r'(?<=[.!?؟])\s+', text) if len(text) > 150 else [text]:
        if out[-1] and len(out[-1]) + len(s) > 100:
            out.append('')
        out[-1] = (out[-1] + ' ' + s).strip()
    return out


def together(sounds):
    if len(sounds) == 1:
        return sounds[0]
    level = [np.sqrt(np.mean(x[np.abs(x) > .1 * np.abs(x).max()] ** 2)) for x in sounds]
    out = []
    for x, a in zip(sounds, level):
        out += [x * np.median(level) / a, np.zeros(int(.22 * 24000), 'f4')]
    return np.concatenate(out[:-1])


seed, start = sum(name.encode()) * 1000, time.time()
jobs = []
for k in ids:
    if jobs and len(jobs[-1]) == 1 and want[jobs[-1][0]]['voice'] == want[k]['voice']:
        jobs[-1].append(k)
    else:
        jobs.append([k])
at = 0
for pair in jobs:
    v = want[pair[0]]['voice']  # a pair is always one voice
    torch.manual_seed(seed + at)
    quiet['now'] = quiet[v]
    todo, sounds = [(k, t) for k in pair for t in pieces(want[k]['text'])], {k: [] for k in pair}
    for i in range(0, len(todo), 2):
        two = todo[i:i + 2]
        made = model.generate(
            text=[spell(t, v, k in soft) for k, t in two],
            language=['apc'] * len(two),
            voice_clone_prompt=[prompts[v]] * len(two),
            num_step=32 if v in REAL else 16, guidance_scale=2.0, fade_duration=.004, pad_duration=.0)
        for (k, _), y in zip(two, made):
            sounds[k].append(np.asarray(y).squeeze())
    for k in pair:
        part = os.path.join(out, k + '.part.wav')
        sf.write(part, together(sounds[k]), 24000)
        os.replace(part, os.path.join(out, k + '.wav'))
    at += len(pair)
    if at % 10 < 2:
        cool()
    if at % 20 < 2:
        print(at, '/', len(ids), round((time.time() - start) / at, 1), 's each', flush=True)
print('done')
