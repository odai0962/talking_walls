import 'dart:math' as math;
import 'dart:typed_data';

/// آخر لمسة على الصوت قبل ما ينحفظ، زي ما بينعمل بالاستوديو: بلا دندنة تحت الكلام،
/// كل الجمل بنفس العلو (بالشارع بدها تنسمع)، وبلا تكسير ولا طقّة بالأول والآخر.
Float32List finish(Float32List x, int rate) {
  if (x.isEmpty) return x;
  final y = Float32List.fromList(x);
  Biquad.highPass(65, rate).run(y);
  final loud = loudness(y, rate);
  if (loud > -60) {
    final gain = math.pow(10, (target - loud) / 20).toDouble().clamp(0.1, 10.0);
    for (var i = 0; i < y.length; i++) {
      y[i] *= gain;
    }
  }
  limit(y, rate);
  final rise = math.min(y.length, rate * 5 ~/ 1000), fall = math.min(y.length, rate * 15 ~/ 1000);
  for (var i = 0; i < rise; i++) {
    y[i] *= i / rise;
  }
  for (var i = 0; i < fall; i++) {
    y[y.length - 1 - i] *= i / fall;
  }
  return y;
}

/// علو كل الأصوات (LUFS)، وأعلى قمة مسموحة.
const target = -15.0, ceiling = 0.89;

/// بيمسك القمم بس، بلا ما يكسّر الموجة: الصوت بينزل قبل القمة بشوي وبيرجع بعدها.
void limit(Float32List x, int rate) {
  final w = math.max(1, rate * 4 ~/ 1000), n = x.length;
  final need = Float32List(n);
  var any = false;
  for (var i = 0; i < n; i++) {
    final a = x[i].abs();
    need[i] = a > ceiling ? ceiling / a : 1;
    any = any || a > ceiling;
  }
  if (!any) return;
  // أقل قيمة بالشباك (-w..w)، وبعدين معدّلها: دايماً بيضل تحت الحد
  final low = Float32List(n);
  final queue = List<int>.filled(n, 0);
  var head = 0, tail = 0, next = 0;
  for (var i = 0; i < n; i++) {
    while (next < n && next <= i + w) {
      while (tail > head && need[queue[tail - 1]] >= need[next]) {
        tail--;
      }
      queue[tail++] = next++;
    }
    while (queue[head] < i - w) {
      head++;
    }
    low[i] = need[queue[head]];
  }
  var sum = 0.0;
  for (var i = -w; i <= w; i++) {
    sum += low[i.clamp(0, n - 1)];
  }
  for (var i = 0; i < n; i++) {
    x[i] *= sum / (2 * w + 1);
    sum += low[math.min(n - 1, i + w + 1)] - low[math.max(0, i - w)];
  }
}

/// علو الكلام زي ما بتسمعه الدان (ITU-R BS.1770): السكتات ما بتنحسب.
double loudness(Float32List x, int rate) {
  final y = Float32List.fromList(x);
  Biquad.shelf(1681.974450955533, 3.999843853973347, 0.7071752369554196, rate).run(y);
  Biquad.highPass(38.13547087602444, rate, 0.5003270373238773).run(y);
  final block = rate * 2 ~/ 5, step = rate ~/ 10;
  final power = <double>[];
  for (var at = 0; at == 0 || at + block <= y.length; at += step) {
    final end = math.min(y.length, at + block);
    var s = 0.0;
    for (var i = at; i < end; i++) {
      s += y[i] * y[i];
    }
    power.add(s / math.max(1, end - at));
  }
  double lufs(double p) => -0.691 + 10 * math.log(math.max(p, 1e-12)) / math.ln10;
  double mean(Iterable<double> p) => p.isEmpty ? 0 : p.reduce((a, b) => a + b) / p.length;
  final heard = power.where((p) => lufs(p) > -70);
  final gate = lufs(mean(heard)) - 10;
  return lufs(mean(heard.where((p) => lufs(p) > gate)));
}

class Biquad {
  Biquad(this.b0, this.b1, this.b2, this.a1, this.a2);

  factory Biquad.highPass(double f, int rate, [double q = 0.7071]) {
    final k = math.tan(math.pi * f / rate), a0 = 1 + k / q + k * k;
    return Biquad(1 / a0, -2 / a0, 1 / a0, 2 * (k * k - 1) / a0, (1 - k / q + k * k) / a0);
  }

  factory Biquad.shelf(double f, double db, double q, int rate) {
    final k = math.tan(math.pi * f / rate), v = math.pow(10, db / 20).toDouble(), vb = math.pow(v, 0.4996667741545416);
    final a0 = 1 + k / q + k * k;
    return Biquad(
      (v + vb * k / q + k * k) / a0,
      2 * (k * k - v) / a0,
      (v - vb * k / q + k * k) / a0,
      2 * (k * k - 1) / a0,
      (1 - k / q + k * k) / a0,
    );
  }

  final double b0, b1, b2, a1, a2;

  void run(Float32List x) {
    var x1 = 0.0, x2 = 0.0, y1 = 0.0, y2 = 0.0;
    for (var i = 0; i < x.length; i++) {
      final v = x[i], y = b0 * v + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2;
      x2 = x1;
      x1 = v;
      y2 = y1;
      y1 = y;
      x[i] = y;
    }
  }
}

/// بيغيّر الطبقة: pitch=1.1 بيقصّر الموجة 10%.
Float32List resample(Float32List x, double pitch) {
  if ((pitch - 1).abs() < 0.005) return x;
  const reach = 16, fine = 256;
  // sinc بنافذة: بلا خشخشة عالية زي اللي بتطلع من خط مستقيم بين العيّنات
  final cut = math.min(1.0, 1 / pitch);
  final kernel = Float64List((2 * reach) * fine + 1);
  for (var i = 0; i < kernel.length; i++) {
    final t = i / fine - reach, a = math.pi * t * cut;
    kernel[i] = (t.abs() < 1e-9 ? 1 : math.sin(a) / a) * cut * (0.5 + 0.5 * math.cos(math.pi * t / reach));
  }
  final n = (x.length / pitch).floor();
  final y = Float32List(n);
  for (var i = 0; i < n; i++) {
    final p = i * pitch, k = p.floor(), f = p - k;
    var s = 0.0;
    for (var j = 1 - reach; j <= reach; j++) {
      final m = k + j;
      if (m < 0 || m >= x.length) continue;
      s += x[m] * kernel[((j - f + reach) * fine).round()];
    }
    y[i] = s;
  }
  return y;
}

/// WAV 16 بت. الصوت أعلى من الحد بس إذا اللي كتبه غلط، وساعتها بننزّله كله.
Uint8List wav(Float32List samples, int sampleRate) {
  var peak = 0.0;
  for (final s in samples) {
    peak = math.max(peak, s.abs());
  }
  final gain = peak > 0.99 ? 0.99 / peak : 1.0;
  final out = ByteData(44 + samples.length * 2);
  void tag(int at, String s) {
    for (var i = 0; i < 4; i++) {
      out.setUint8(at + i, s.codeUnitAt(i));
    }
  }

  tag(0, 'RIFF');
  out.setUint32(4, 36 + samples.length * 2, Endian.little);
  tag(8, 'WAVE');
  tag(12, 'fmt ');
  out.setUint32(16, 16, Endian.little);
  out.setUint16(20, 1, Endian.little);
  out.setUint16(22, 1, Endian.little);
  out.setUint32(24, sampleRate, Endian.little);
  out.setUint32(28, sampleRate * 2, Endian.little);
  out.setUint16(32, 2, Endian.little);
  out.setUint16(34, 16, Endian.little);
  tag(36, 'data');
  out.setUint32(40, samples.length * 2, Endian.little);
  for (var i = 0; i < samples.length; i++) {
    out.setInt16(44 + i * 2, (samples[i] * gain * 32767).round().clamp(-32768, 32767), Endian.little);
  }
  return out.buffer.asUint8List();
}
