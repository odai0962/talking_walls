"""بيحوّل نموذج libtashkeel (رخصة MIT) من ONNX لملف أرقام بسيط بيقرأه lib/voice/tashkeel.dart.

مرة وحدة بس، والناتج محفوظ بـ assets/voice/tashkeel.bin.
    python tools/export_tashkeel.py model.onnx assets/voice/tashkeel.bin
المصدر: https://github.com/mush42/libtashkeel (نسخة OHF-Voice/piper1-gpl)
"""
import sys

import numpy as np
import onnx
from onnx import numpy_helper as nh

g = onnx.load(sys.argv[1]).graph
init = {t.name: nh.to_array(t) for t in g.initializer}
const = {n.output[0]: nh.to_array(n.attribute[0].t) for n in g.node
         if n.op_type == 'Constant' and n.attribute[0].HasField('t')}
node = {n.name: n for n in g.node}
out = []


def put(a):
    out.append(np.asarray(a, dtype='<f4').ravel())


def w(name, i):
    n = node[name].input[i]
    return init[n] if n in init else const[n]


def matmul(name):
    put(next(init[i] for i in node[name].input if i in init))


def norm(p):
    put(init[p + '.weight'])
    put(init[p + '.bias'])


put(init['char_emb.weight'])
put(init['diac_emb.weight'])
for i in range(3):
    matmul(f'/dense/dense.{i}/MatMul')
    put(init[f'dense.{i}.bias'])
for i in range(4):
    put(w(f'/conv.{i}/conv/Conv', 1))
    put(init[f'conv.{i}.conv.bias'])
put(w('/pos_enc/Einsum', 0) if node['/pos_enc/Einsum'].input[0] in const else w('/pos_enc/Einsum', 1))
put(init['pos_enc.scale'])
for l in range(3):
    a = f'attn_layers.{l}.'
    for part in ('ffm1', 'attn', 'ccm', 'ffm2'):
        if part.startswith('ffm'):
            norm(f'{a}{part}.ffm.0')
            for k in (1, 4):
                matmul(f'/attn_layers.{l}/{part}/ffm/ffm.{k}/MatMul')
                put(init[f'{a}{part}.ffm.{k}.bias'])
        elif part == 'attn':
            norm(a + 'attn.layernorm')
            for k in 'qkvo':
                matmul(f'/attn_layers.{l}/attn/attn/{k}_proj/MatMul')
        else:
            norm(a + 'ccm.layernorm')
            for k in (1, 2, 3):
                n = f'/attn_layers.{l}/ccm/gru{k}/gru/GRU'
                for i in (1, 2, 3):
                    put(w(n, i))
            for k in ('weight', 'bias', 'running_mean', 'running_var'):
                put(init[a + 'ccm.batchnorm.' + k])
    norm(a + 'post_norm')
norm('res_layernorm')
matmul('/fc_out/MatMul')
put(init['fc_out.bias'])
data = np.concatenate(out)
data.tofile(sys.argv[2])
print(len(data), 'floats')
