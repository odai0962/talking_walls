"""What does a listener understand? Whisper writes down each take; pick.py compares it with the text.

    python tools/voices/hear.py t1 [t2 ...]      needs faster-whisper and TW_WHISPER (a large-v3 folder)
"""
import os, sys, time

import numpy as np
import soundfile as sf

from common import HOME, WORK, cool, load, save, takes

for d in os.environ.get('TW_CUDA', '').split(os.pathsep):
    if d:
        os.add_dll_directory(d)
        os.environ['PATH'] = d + os.pathsep + os.environ['PATH']
from faster_whisper import WhisperModel

device = os.environ.get('TW_DEVICE', 'cuda')  # cpu works too, about 7 s a sentence
model = WhisperModel(os.environ.get('TW_WHISPER', os.path.join(HOME, 'models', 'large-v3')), device=device, compute_type='int8_float16' if device == 'cuda' else 'int8', cpu_threads=4)
for name in sys.argv[1:]:
    folder, path = os.path.join(WORK, name), os.path.join(WORK, name + '.heard.json')
    heard, start = load(path), time.time()
    todo = [k for k in takes(folder) if k not in heard]
    for i, k in enumerate(todo):
        x, sr = sf.read(os.path.join(folder, k + '.wav'), dtype='float32')
        n = round(len(x) * 16000 / sr)
        x = (np.fft.irfft(np.fft.rfft(x)[:n // 2 + 1], n) * n / len(x)).astype('f4')
        heard[k] = ' '.join(s.text.strip() for s in model.transcribe(x, language='ar', beam_size=5, condition_on_previous_text=False)[0])
        if i % 25 == 24:
            cool()
            save(path, heard)
            print(name, i + 1, '/', len(todo), round((time.time() - start) / (i + 1), 2), 's each', flush=True)
    save(path, heard)
    print(name, len(heard), flush=True)
