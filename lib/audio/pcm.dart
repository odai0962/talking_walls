import 'dart:math' as math;
import 'dart:typed_data';

/// صوت مفكوك من ملف WAV: عيّنات قناة وحدة (-1..1) وكم عيّنة بالثانية.
class Pcm {
  Pcm(this.samples, this.rate);

  final Float32List samples;
  final int rate;

  double get seconds => samples.length / rate;

  /// بيقرأ WAV (PCM 8/16/24/32 أو float). بيرجّع null إذا الملف مش WAV مفهوم.
  static Pcm? fromWav(Uint8List bytes) {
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
      if (id == 'fmt ' && body + 16 <= bytes.length) {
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

    final frameBytes = bits ~/ 8 * channels;
    if (frameBytes == 0) return null;
    final frames = dataSize ~/ frameBytes;
    if (frames == 0) return null;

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

    final out = Float32List(frames);
    for (var i = 0; i < frames; i++) {
      out[i] = sampleAt(dataStart + i * frameBytes);
    }
    return Pcm(out, sampleRate);
  }

  /// نفس الصوت بعدد عيّنات تاني بالثانية.
  Pcm at(int newRate) {
    if (newRate == rate) return this;
    final n = (samples.length * newRate / rate).floor();
    final out = Float32List(n);
    for (var i = 0; i < n; i++) {
      final p = i * rate / newRate;
      final k = p.floor();
      final a = samples[math.min(k, samples.length - 1)], b = samples[math.min(k + 1, samples.length - 1)];
      out[i] = a + (b - a) * (p - k);
    }
    return Pcm(out, newRate);
  }
}
