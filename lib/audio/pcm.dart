import 'dart:math' as math;
import 'dart:typed_data';

/// صوت مفكوك من ملف WAV: عيّنات قناة وحدة (-1..1) وكم عيّنة بالثانية.
class Pcm {
  Pcm(this.samples, this.rate);

  final Float32List samples;
  final int rate;

  double get seconds => samples.length / rate;

  /// بيقرأ WAV (PCM 8/16/24/32 أو float أو IMA ADPCM). بيرجّع null إذا الملف مش WAV مفهوم.
  static Pcm? fromWav(Uint8List bytes) {
    if (bytes.length < 44) return null;
    final data = ByteData.sublistView(bytes);
    String tag(int o) => String.fromCharCodes(bytes.sublist(o, o + 4));
    if (tag(0) != 'RIFF' || tag(8) != 'WAVE') return null;

    var format = 0, channels = 0, sampleRate = 0, bits = 0, block = 0, total = 0;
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
        block = data.getUint16(body + 12, Endian.little);
        bits = data.getUint16(body + 14, Endian.little);
        if (format == 0xFFFE && size >= 26) {
          format = data.getUint16(body + 24, Endian.little); // WAVE_FORMAT_EXTENSIBLE
        }
      } else if (id == 'fact' && body + 4 <= bytes.length) {
        total = data.getUint32(body, Endian.little);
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
    if (format == 17 && channels == 1 && block > 4) {
      final all = _adpcm(ByteData.sublistView(bytes, dataStart, dataStart + dataSize), block);
      return Pcm(total > 0 && total < all.length ? Float32List.sublistView(all, 0, total) : all, sampleRate);
    }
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

  static const _steps = [
    7, 8, 9, 10, 11, 12, 13, 14, 16, 17, 19, 21, 23, 25, 28, 31, 34, 37, 41, 45, 50, 55, 60, 66, 73, 80, 88, 97, 107, 118, //
    130, 143, 157, 173, 190, 209, 230, 253, 279, 307, 337, 371, 408, 449, 494, 544, 598, 658, 724, 796, 876, 963, 1060, 1166, //
    1282, 1411, 1552, 1707, 1878, 2066, 2272, 2499, 2749, 3024, 3327, 3660, 4026, 4428, 4871, 5358, 5894, 6484, 7132, 7845, //
    8630, 9493, 10442, 11487, 12635, 13899, 15289, 16818, 18500, 20350, 22385, 24623, 27086, 29794, 32767,
  ];
  static const _moves = [-1, -1, -1, -1, 2, 4, 6, 8];

  /// IMA ADPCM: ربع حجم الـ WAV العادي. هيك مئات الجمل المسجّلة بتوسع جوّا التطبيق.
  static Float32List _adpcm(ByteData d, int block) {
    final out = <double>[];
    for (var at = 0; at + 4 < d.lengthInBytes; at += block) {
      var v = d.getInt16(at, Endian.little);
      var i = math.min(d.getUint8(at + 2), 88);
      out.add(v / 32768);
      for (var p = at + 4; p < math.min(at + block, d.lengthInBytes); p++) {
        final b = d.getUint8(p);
        for (final n in [b & 15, b >> 4]) {
          final s = _steps[i];
          final change = (s >> 3) + (n & 1 != 0 ? s >> 2 : 0) + (n & 2 != 0 ? s >> 1 : 0) + (n & 4 != 0 ? s : 0);
          v = (n & 8 != 0 ? v - change : v + change).clamp(-32768, 32767);
          i = (i + _moves[n & 7]).clamp(0, 88);
          out.add(v / 32768);
        }
      }
    }
    return Float32List.fromList(out);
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
