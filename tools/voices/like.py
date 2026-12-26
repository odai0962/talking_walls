"""Is it still the same person? How close each take is to the voice's sample (0..1). A low number is a glitch.

    python tools/voices/like.py t1      needs sherpa-onnx and models/speaker/spk.onnx (a speaker embedding model)
"""
import glob, os, sys

import numpy as np
import sherpa_onnx
import soundfile as sf

from common import MODELS, WORK, load, said, sample, save, takes

model = sherpa_onnx.SpeakerEmbeddingExtractor(sherpa_onnx.SpeakerEmbeddingExtractorConfig(
    model=os.path.join(MODELS, 'speaker', 'spk.onnx'), num_threads=3))


def voice(path):
    x, sr = sf.read(path, dtype='float32')
    n = int(len(x) * 16000 / sr)
    s = model.create_stream()
    s.accept_waveform(16000, np.interp(np.arange(n) * sr / 16000, np.arange(len(x)), x).astype('f4'))
    s.input_finished()
    e = np.array(model.compute(s))
    return e / np.linalg.norm(e)


want, samples = said(), {}
for name in sys.argv[1:]:
    path = os.path.join(WORK, name + '.like.json')
    like = load(path)
    for k in takes(os.path.join(WORK, name)):
        if k in like or k not in want:
            continue
        v = want[k]['voice']
        if v not in samples:
            samples[v] = np.stack([voice(f) for f in sorted(glob.glob(os.path.join(sample(v), v + '*.wav')))])
        like[k] = round(float((samples[v] @ voice(os.path.join(WORK, name, k + '.wav'))).max()), 3)
    save(path, like)
    print(name, len(like), 'mean %.2f' % np.mean(list(like.values())))
