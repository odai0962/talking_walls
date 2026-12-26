"""Records sentences in the voices of samples/ (designed voices, nobody real), and in Abu Hussam's own voice, with
his consent, from TW_VOICES/private/. About 4 s each on a 6 GB card, twice that for Abu Hussam.

    python tools/voices/record.py t1              every sentence the app has no file for
    python tools/voices/record.py t2 weak.json    only these (a list of names, from pick.py)

A take that exists is skipped, so it can be stopped and started again. Another folder name = other takes.
"""
import os, sys, time

import numpy as np
import soundfile as sf
import torch
import omnivoice.models.omnivoice as om
from omnivoice import OmniVoice

from common import MODELS, REAL, VOICES, WORK, load, recorded, said, sample, spell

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
prompts = {}
for v in sorted({want[k]['voice'] for k in ids}):
    wav, kept = os.path.join(sample(v), v + '.wav'), os.path.join(WORK, 'prompts', v + '.pt')
    os.makedirs(os.path.dirname(kept), exist_ok=True)
    if not os.path.exists(kept) or os.path.getmtime(kept) < os.path.getmtime(wav):
        with open(wav[:-4] + '.txt', encoding='utf-8') as f:
            model.create_voice_clone_prompt(wav, f.read().strip()).save(kept)
    prompts[v] = om.VoiceClonePrompt.load(kept)
    torch.cuda.empty_cache()

seed, start = sum(name.encode()) * 1000, time.time()
jobs = []
for k in ids:
    if jobs and len(jobs[-1]) == 1 and want[jobs[-1][0]]['voice'] == want[k]['voice']:
        jobs[-1].append(k)
    else:
        jobs.append([k])
at = 0
for pair in jobs:
    voices = [want[k]['voice'] for k in pair]
    torch.manual_seed(seed + at)
    sounds = model.generate(
        text=[spell(want[k]['text'], v, k in soft) for k, v in zip(pair, voices)],
        language=['apc'] * len(pair),
        voice_clone_prompt=[prompts[v] for v in voices],
        num_step=32 if voices[0] in REAL else 16, guidance_scale=2.0)
    for k, y in zip(pair, sounds):
        part = os.path.join(out, k + '.part.wav')
        sf.write(part, np.asarray(y).squeeze(), 24000)
        os.replace(part, os.path.join(out, k + '.wav'))
    at += len(pair)
    if at % 20 < 2:
        print(at, '/', len(ids), round((time.time() - start) / at, 1), 's each', flush=True)
print('done')
