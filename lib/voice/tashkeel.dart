import 'dart:math' as math;
import 'dart:typed_data';

/// المُشكِّل: بيحط الحركات على النص العربي (libtashkeel، رخصة MIT).
/// مكتوب بـ Dart صافي عشان يشتغل بأي جهاز بدون مكتبات إضافية وبدون نت.
/// الأوزان بـ assets/voice/tashkeel.bin، وعمله tools/export_tashkeel.py.
class Tashkeel {
  Tashkeel(ByteData data) : _r = _Reader(data) {
    _charEmb = _r.take(54 * _d);
    _diacEmb = _r.take(16 * _d);
    const dims = [_d, 256, 128, _d];
    for (var i = 0; i < 3; i++) {
      _dense.add(_Linear(_r, dims[i], dims[i + 1]));
    }
    for (var i = 0; i < 4; i++) {
      _conv.add(_Conv(_r, _d, 2 * i + 1));
    }
    _invFreq = _r.take(_d ~/ 2);
    _posScale = _r.take(1)[0];
    for (var i = 0; i < 3; i++) {
      _layers.add(_Layer(_r));
    }
    _resNorm = _Norm(_r, _d);
    _out = _Linear(_r, _d, _nOut);
    if (!_r.atEnd) throw const FormatException('ملف المُشكِّل مش مطابق');
  }

  static const _d = 56;
  static const _nOut = 15;
  static const _chars = ' #!"()-./:[]«»،؛؟ءآأؤإئابةتثجحخدذرزسشصضطظعغفقكلمنهوىي';
  static const _diacs = ['', '', 'ً', 'ٌ', 'ٍ', 'َ', 'ُ', 'ِ', 'ًّ', 'ٌّ', 'ٍّ', 'َّ', 'ُّ', 'ِّ', 'ْ', 'ّ'];
  static final Map<String, int> _charId = {
    for (var i = 0; i < _chars.length; i++) _chars[i]: i + 1,
  };
  static bool isDiacritic(String c) {
    final u = c.codeUnitAt(0);
    return u >= 0x64B && u <= 0x652;
  }

  final _Reader _r;
  late final Float32List _charEmb, _diacEmb, _invFreq;
  late final double _posScale;
  final List<_Linear> _dense = [];
  final List<_Conv> _conv = [];
  final List<_Layer> _layers = [];
  late final _Norm _resNorm;
  late final _Linear _out;

  /// الحركات اللي بالنص أصلاً بتنستخدم كتلميح، والناتج للنص كله.
  String call(String text) {
    final ids = <int>[];
    final hints = <int>[];
    final kept = StringBuffer();
    final slots = <int>[]; // لكل حرف بالنص: رقمه بالنموذج أو -1
    var i = 0;
    while (i < text.length) {
      final c = text[i++];
      if (isDiacritic(c)) continue;
      var diac = '';
      while (i < text.length && isDiacritic(text[i])) {
        diac += text[i++];
      }
      kept.write(c);
      final digit = c.codeUnitAt(0);
      final isNum = (digit >= 0x30 && digit <= 0x39) || (digit >= 0x660 && digit <= 0x669);
      final id = _charId[isNum ? '#' : c];
      if (id == null) {
        slots.add(-1);
        continue;
      }
      slots.add(ids.length);
      ids.add(id);
      // الشدّة لازم تكون قبل الحركة
      if (diac.length == 2 && diac[1] == 'ّ') diac = diac[1] + diac[0];
      final h = _hint[diac] ?? 1;
      hints.add(h);
    }
    if (ids.isEmpty) return text;
    final pred = predict(ids, hints);
    final out = StringBuffer();
    final clean = kept.toString();
    for (var k = 0; k < clean.length; k++) {
      out.write(clean[k]);
      if (slots[k] >= 0) out.write(_diacs[pred[slots[k]]]);
    }
    return out.toString();
  }

  static final Map<String, int> _hint = {
    '': 1,
    for (var i = 2; i < _diacs.length; i++) ...{
      _diacs[i]: i,
      if (_diacs[i].length == 2) 'ّ${_diacs[i].replaceAll('ّ', '')}': i,
    },
  };

  List<int> predict(List<int> ids, List<int> hints) {
    final n = ids.length;
    var x = Float32List(n * _d);
    for (var t = 0; t < n; t++) {
      for (var k = 0; k < _d; k++) {
        x[t * _d + k] = _charEmb[ids[t] * _d + k] * 16 + _diacEmb[hints[t] * _d + k] * 32;
      }
    }
    for (final l in _dense) {
      x = l(x, n);
    }
    for (final c in _conv) {
      x = c(x, n);
    }
    final res = x;
    final pos = Float32List(n * _d);
    const half = _d ~/ 2;
    for (var t = 0; t < n; t++) {
      for (var k = 0; k < half; k++) {
        pos[t * _d + k] = math.sin(t * _invFreq[k]) * _posScale;
        pos[t * _d + half + k] = math.cos(t * _invFreq[k]) * _posScale;
      }
    }
    for (final l in _layers) {
      x = l(x, n, pos);
      _tanh(x);
    }
    for (var k = 0; k < x.length; k++) {
      x[k] += res[k];
    }
    final y = _out(_resNorm(x, n), n);
    return [
      for (var t = 0; t < n; t++)
        () {
          var best = 0;
          for (var k = 1; k < _nOut; k++) {
            if (y[t * _nOut + k] > y[t * _nOut + best]) best = k;
          }
          return best;
        }(),
    ];
  }
}

void _tanh(Float32List x) {
  for (var i = 0; i < x.length; i++) {
    final e = math.exp(2 * x[i].clamp(-20.0, 20.0));
    x[i] = (e - 1) / (e + 1);
  }
}

double _sigmoid(double v) => 1 / (1 + math.exp(-v));

class _Reader {
  _Reader(ByteData d) : _all = Float32List(d.lengthInBytes ~/ 4) {
    for (var i = 0; i < _all.length; i++) {
      _all[i] = d.getFloat32(i * 4, Endian.little);
    }
  }
  final Float32List _all;
  int _at = 0;
  bool get atEnd => _at == _all.length;
  Float32List take(int n) => Float32List.sublistView(_all, _at, _at += n);
}

class _Linear {
  _Linear(_Reader r, this.inD, this.outD, {bool bias = true}) {
    w = r.take(inD * outD);
    b = bias ? r.take(outD) : null;
  }
  final int inD, outD;
  late final Float32List w;
  late final Float32List? b;

  Float32List call(Float32List x, int n) {
    final y = Float32List(n * outD);
    final bias = b;
    for (var t = 0; t < n; t++) {
      final o = t * outD;
      if (bias != null) y.setRange(o, o + outD, bias);
      for (var i = 0; i < inD; i++) {
        final v = x[t * inD + i];
        if (v == 0) continue;
        final wi = i * outD;
        for (var j = 0; j < outD; j++) {
          y[o + j] += v * w[wi + j];
        }
      }
    }
    return y;
  }
}

class _Conv {
  _Conv(_Reader r, this.d, this.k)
      : w = r.take(d * d * k),
        b = r.take(d);
  final int d, k;
  final Float32List w, b;

  Float32List call(Float32List x, int n) {
    final y = Float32List(n * d);
    final pad = k ~/ 2;
    for (var t = 0; t < n; t++) {
      for (var o = 0; o < d; o++) {
        var s = b[o];
        for (var i = 0; i < d; i++) {
          final wi = (o * d + i) * k;
          for (var q = 0; q < k; q++) {
            final p = t + q - pad;
            if (p >= 0 && p < n) s += w[wi + q] * x[p * d + i];
          }
        }
        y[t * d + o] = s;
      }
    }
    return y;
  }
}

class _Norm {
  _Norm(_Reader r, this.d)
      : w = r.take(d),
        b = r.take(d);
  final int d;
  final Float32List w, b;

  Float32List call(Float32List x, int n) {
    final y = Float32List(n * d);
    for (var t = 0; t < n; t++) {
      var m = 0.0, v = 0.0;
      for (var i = 0; i < d; i++) {
        m += x[t * d + i];
      }
      m /= d;
      for (var i = 0; i < d; i++) {
        final e = x[t * d + i] - m;
        v += e * e;
      }
      final s = 1 / math.sqrt(v / d + 1e-5);
      for (var i = 0; i < d; i++) {
        y[t * d + i] = (x[t * d + i] - m) * s * w[i] + b[i];
      }
    }
    return y;
  }
}

class _Ffm {
  _Ffm(_Reader r)
      : norm = _Norm(r, 56),
        a = _Linear(r, 56, 224),
        b = _Linear(r, 224, 56);
  final _Norm norm;
  final _Linear a, b;

  void addTo(Float32List x, int n) {
    final h = a(norm(x, n), n);
    for (var i = 0; i < h.length; i++) {
      h[i] *= _sigmoid(h[i]);
    }
    final y = b(h, n);
    for (var i = 0; i < x.length; i++) {
      x[i] += 0.5 * y[i];
    }
  }
}

/// GRU باتجاهين، والاتجاهين بينجمعوا وبيصيروا tanh.
class _Gru {
  _Gru(_Reader r, this.inD, this.h)
      : w = r.take(2 * 3 * h * inD),
        q = r.take(2 * 3 * h * h),
        b = r.take(2 * 6 * h);
  final int inD, h;
  final Float32List w, q, b;

  Float32List call(Float32List x, int n) {
    final y = Float32List(n * h);
    for (var dir = 0; dir < 2; dir++) {
      final wo = dir * 3 * h * inD, ro = dir * 3 * h * h, bo = dir * 6 * h;
      var s = Float32List(h);
      final g = Float32List(3 * h);
      for (var step = 0; step < n; step++) {
        final t = dir == 0 ? step : n - 1 - step;
        for (var j = 0; j < 3 * h; j++) {
          var v = b[bo + j];
          final wj = wo + j * inD;
          for (var i = 0; i < inD; i++) {
            v += w[wj + i] * x[t * inD + i];
          }
          // linear_before_reset: بوابة r بتنضرب بعد الضرب بالأوزان
          var u = b[bo + 3 * h + j];
          final rj = ro + j * h;
          for (var i = 0; i < h; i++) {
            u += q[rj + i] * s[i];
          }
          g[j] = j < 2 * h ? _sigmoid(v + u) : v + g[j - h] * u;
        }
        final next = Float32List(h);
        for (var j = 0; j < h; j++) {
          final e = math.exp(2 * g[2 * h + j].clamp(-20.0, 20.0));
          final cand = (e - 1) / (e + 1);
          final z = g[j];
          next[j] = (1 - z) * cand + z * s[j];
          y[t * h + j] += next[j];
        }
        s = next;
      }
    }
    _tanh(y);
    return y;
  }
}

class _Layer {
  _Layer(_Reader r)
      : ffm1 = _Ffm(r),
        attnNorm = _Norm(r, 56),
        pq = _Linear(r, 56, 56, bias: false),
        pk = _Linear(r, 56, 56, bias: false),
        pv = _Linear(r, 56, 56, bias: false),
        po = _Linear(r, 56, 56, bias: false),
        ccmNorm = _Norm(r, 56),
        gru1 = _Gru(r, 56, 112),
        gru2 = _Gru(r, 56, 112),
        gru3 = _Gru(r, 112, 56),
        bnW = r.take(112),
        bnB = r.take(112),
        bnM = r.take(112),
        bnV = r.take(112),
        ffm2 = _Ffm(r),
        post = _Norm(r, 56);

  final _Ffm ffm1;
  final _Norm attnNorm;
  final _Linear pq, pk, pv, po;
  final _Norm ccmNorm;
  final _Gru gru1, gru2, gru3;
  final Float32List bnW, bnB, bnM, bnV;
  final _Ffm ffm2;
  final _Norm post;

  Float32List call(Float32List input, int n, Float32List pos) {
    final x = Float32List.fromList(input);
    ffm1.addTo(x, n);

    final a = attnNorm(x, n);
    for (var i = 0; i < a.length; i++) {
      a[i] += pos[i];
    }
    final q = pq(a, n), k = pk(a, n), v = pv(a, n);
    const heads = 8, hd = 7;
    final o = Float32List(n * 56);
    final scale = 1 / math.sqrt(hd);
    final score = Float64List(n);
    for (var h = 0; h < heads; h++) {
      for (var t = 0; t < n; t++) {
        var top = double.negativeInfinity;
        for (var p = 0; p < n; p++) {
          var s = 0.0;
          for (var i = h * hd; i < (h + 1) * hd; i++) {
            s += q[t * 56 + i] * k[p * 56 + i];
          }
          score[p] = s * scale;
          if (score[p] > top) top = score[p];
        }
        var sum = 0.0;
        for (var p = 0; p < n; p++) {
          sum += score[p] = math.exp(score[p] - top);
        }
        for (var p = 0; p < n; p++) {
          final f = score[p] / sum;
          for (var i = h * hd; i < (h + 1) * hd; i++) {
            o[t * 56 + i] += f * v[p * 56 + i];
          }
        }
      }
    }
    final att = po(o, n);
    for (var i = 0; i < x.length; i++) {
      x[i] += att[i];
    }

    final g1 = gru1(ccmNorm(x, n), n);
    final glu = Float32List(n * 56);
    for (var t = 0; t < n; t++) {
      for (var i = 0; i < 56; i++) {
        glu[t * 56 + i] = g1[t * 112 + i] * _sigmoid(g1[t * 112 + 56 + i]);
      }
    }
    final g2 = gru2(glu, n);
    for (var t = 0; t < n; t++) {
      for (var i = 0; i < 112; i++) {
        final z = (g2[t * 112 + i] - bnM[i]) / math.sqrt(bnV[i] + 1e-5) * bnW[i] + bnB[i];
        g2[t * 112 + i] = z * _sigmoid(z);
      }
    }
    final g3 = gru3(g2, n);
    for (var i = 0; i < x.length; i++) {
      x[i] += g3[i];
    }
    ffm2.addTo(x, n);
    return post(x, n);
  }
}
