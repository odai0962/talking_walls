import 'dart:math' as math;
import 'dart:typed_data';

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
    if (bytes.length < 44) return null;
    final data = ByteData.sublistView(bytes);
    String tag(int o) => String.fromCharCodes(bytes.sublist(o, o + 4));
    if (tag(0) != 'RIFF' || tag(8) != 'WAVE') return null;

    var format = 0, channels = 0, sampleRate = 0, bits = 0;
    int? dataStart;
    var dataSize = 0;
    var p = 12;
    while (p + 8 <= bytes.length) {
      final id = tag(p);
      var size = data.getUint32(p + 4, Endian.little);
      final body = p + 8;
      if (id == 'fmt ') {
        format = data.getUint16(body, Endian.little);
        channels = data.getUint16(body + 2, Endian.little);
        sampleRate = data.getUint32(body + 4, Endian.little);
        bits = data.getUint16(body + 14, Endian.little);
        if (format == 0xFFFE && size >= 26) {
          format = data.getUint16(body + 24, Endian.little); // WAVE_FORMAT_EXTENSIBLE
        }
      } else if (id == 'data') {
        dataStart = body;
        // بعض الأدوات بتكتب الحجم صفر أو أكبر من الملف: منكمّل لآخر الملف
        if (size == 0 || size == 0xFFFFFFFF || body + size > bytes.length) {
          size = bytes.length - body;
        }
        dataSize = size;
        break;
      }
      p = body + size + (size.isOdd ? 1 : 0);
    }
    if (dataStart == null || channels == 0 || sampleRate == 0 || bits == 0) return null;
    if (format != 1 && format != 3) return null;

    final bytesPerSample = bits ~/ 8;
    final frameBytes = bytesPerSample * channels;
    final totalFrames = dataSize ~/ frameBytes;
    if (totalFrames == 0) return null;

    double sampleAt(int offset) {
      if (format == 3) {
        return bits == 64
            ? data.getFloat64(offset, Endian.little)
            : data.getFloat32(offset, Endian.little);
      }
      switch (bits) {
        case 8:
          return (data.getUint8(offset) - 128) / 128.0;
        case 16:
          return data.getInt16(offset, Endian.little) / 32768.0;
        case 24:
          final v = data.getUint8(offset) |
              (data.getUint8(offset + 1) << 8) |
              (data.getInt8(offset + 2) << 16);
          return v / 8388608.0;
        case 32:
          return data.getInt32(offset, Endian.little) / 2147483648.0;
      }
      return 0;
    }

    const frameSeconds = 0.02;
    final window = math.max(1, (sampleRate * frameSeconds).round());
    final rms = <double>[];
    for (var start = 0; start < totalFrames; start += window) {
      final end = math.min(totalFrames, start + window);
      var sum = 0.0;
      // كل عيّنتين كفاية للحساب، وأسرع
      var count = 0;
      for (var f = start; f < end; f += 2) {
        final s = sampleAt(dataStart + f * frameBytes);
        sum += s * s;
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
