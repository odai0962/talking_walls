import 'dart:math' as math;
import 'dart:typed_data';

import 'pcm.dart';

/// علو الصوت بكل لحظة (0..1)، بنستخدمه لفتحة التم (FR-004).
class Envelope {
  Envelope(this.levels, {this.frameSeconds = 0.02});

  final List<double> levels;
  final double frameSeconds;

  Duration get duration =>
      Duration(microseconds: (levels.length * frameSeconds * 1e6).round());

  double at(Duration position) {
    if (levels.isEmpty) return 0;
    final t = position.inMicroseconds / 1e6 / frameSeconds;
    final i = t.floor();
    if (i < 0 || i >= levels.length) return 0;
    final next = i + 1 < levels.length ? levels[i + 1] : 0.0;
    final f = t - i;
    return levels[i] * (1 - f) + next * f;
  }

  /// حركة تم تقريبية (مقاطع كلام) لما ما نقدر نقرأ الصوت نفسه (مثلاً ملف mp3).
  factory Envelope.simulated(Duration duration, {int seed = 7}) {
    const frame = 0.02;
    final n = math.max(1, (duration.inMilliseconds / 1000 / frame).round());
    final rnd = math.Random(seed);
    final levels = List<double>.filled(n, 0);
    var i = 0;
    while (i < n) {
      final syllable = 6 + rnd.nextInt(9); // 120..340ms
      final peak = 0.45 + rnd.nextDouble() * 0.55;
      for (var k = 0; k < syllable && i < n; k++, i++) {
        levels[i] = peak * math.sin(math.pi * (k + 0.5) / syllable);
      }
      if (rnd.nextDouble() < 0.18) i += 4 + rnd.nextInt(10); // وقفة قصيرة
    }
    return Envelope(levels, frameSeconds: frame);
  }

  /// بيقرأ ملف WAV (PCM 8/16/24/32 أو float) وبيحسب علو الصوت كل 20ms.
  /// بيرجّع null إذا الملف مش WAV مفهوم.
  static Envelope? fromWav(Uint8List bytes) {
    final pcm = Pcm.fromWav(bytes);
    return pcm == null ? null : Envelope.of(pcm);
  }

  factory Envelope.of(Pcm pcm) {
    const frameSeconds = 0.02;
    final x = pcm.samples;
    final window = math.max(1, (pcm.rate * frameSeconds).round());
    final rms = <double>[];
    for (var start = 0; start < x.length; start += window) {
      final end = math.min(x.length, start + window);
      var sum = 0.0;
      // كل عيّنتين كفاية للحساب، وأسرع
      var count = 0;
      for (var f = start; f < end; f += 2) {
        sum += x[f] * x[f];
        count++;
      }
      rms.add(count == 0 ? 0 : math.sqrt(sum / count));
    }
    return Envelope(_normalize(rms), frameSeconds: frameSeconds);
  }

  static List<double> _normalize(List<double> rms) {
    if (rms.isEmpty) return rms;
    final sorted = [...rms]..sort();
    double pct(double q) => sorted[math.min(sorted.length - 1, (q * sorted.length).floor())];
    final peak = math.max(pct(0.95), 1e-4);
    final floor = math.min(pct(0.15) * 1.2, peak * 0.3);
    return [
      for (final v in rms)
        math.pow(((v - floor) / (peak - floor)).clamp(0.0, 1.0), 0.75).toDouble(),
    ];
  }
}
