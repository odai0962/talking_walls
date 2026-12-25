import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

import '../util/crash_guard.dart';
import 'jordanian.dart';
import 'tashkeel.dart';

/// أصوات الحيطان المجانية اللي بتشتغل جوّا الموبايل، بدون نت وبدون اشتراك:
///  - kareem: صوت رجّال (Piper، أردني)
///  - nabra: صوت بنت (Nabra-82M)
///
/// كل الشغل بـ isolate لحاله عشان الكاميرا ما تعلّق.
class LocalVoice {
  static const _dir = 'assets/voice/';
  static const _files = {
    'kareem': ['kareem.onnx', 'kareem.tokens.txt'],
    'nabra': ['nabra.onnx', 'nabra.voices.bin', 'nabra.tokens.txt'],
  };

  /// زيد الرقم إذا تغيّرت ملفات الأصوات نفسها.
  static const version = 1;

  /// زيده إذا تغيّر اللفظ بس (القاموس): الأصوات المحفوظة بتنعمل من جديد بدون ما ننسخ الملفات الكبيرة.
  static const speech = 2;

  Future<SendPort>? _worker;
  int _nextId = 0;
  final Set<String> _proven = {};
  final Map<int, Completer<void>> _waiting = {};

  Future<SendPort> _start() async {
    final manifest = (await AssetManifest.loadFromAssetBundle(rootBundle)).listAssets().toSet();
    final dir = Directory('${(await getApplicationSupportDirectory()).path}/voice_v$version');
    await dir.create(recursive: true);
    final available = <String>[];
    for (final MapEntry(key: name, value: files) in _files.entries) {
      if (!files.every((f) => manifest.contains('$_dir$f'))) continue;
      for (final f in files) {
        await _unpack(f, dir);
      }
      if (name == 'kareem') await teachG(dir);
      available.add(name);
    }
    if (available.isEmpty) {
      throw StateError('ملفات الأصوات مش موجودة (dart run tools/get_voices.dart)');
    }
    final tashkeel = await rootBundle.load('${_dir}tashkeel.bin');

    final ready = Completer<SendPort>();
    final port = ReceivePort();
    port.listen((Object? m) {
      if (m is SendPort) {
        ready.complete(m);
      } else if (m is (int, String?)) {
        final c = _waiting.remove(m.$1);
        m.$2 == null ? c?.complete() : c?.completeError(StateError(m.$2!));
      } else {
        // الـ isolate وقع: كل اللي بيستنّوا بياخدوا خطأ وبيرجعوا لصوت الموبايل
        final e = StateError('الصوت المحلي وقف: $m');
        if (!ready.isCompleted) ready.completeError(e);
        for (final c in _waiting.values.toList()) {
          c.completeError(e);
        }
        _waiting.clear();
        _worker = null;
      }
    });
    await Isolate.spawn(
      _run,
      _Boot(port.sendPort, dir.path, tashkeel.buffer.asUint8List(tashkeel.offsetInBytes, tashkeel.lengthInBytes)),
      onError: port.sendPort,
      debugName: 'voice',
    );
    return ready.future.timeout(const Duration(seconds: 30));
  }

  /// محرّك الصوت بده ملفات حقيقية، فبننسخها من التطبيق أول مرة بس.
  static Future<void> _unpack(String name, Directory dir) async {
    final file = File('${dir.path}/$name');
    if (await file.exists()) return;
    final data = await rootBundle.load('$_dir$name');
    final part = File('${file.path}.part');
    await part.writeAsBytes(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes), flush: true);
    await part.rename(file.path);
  }

  /// بيكتب ملف WAV. pitch أقل من 1 = صوت أعرض (ختيار)، أكتر من 1 = أنعم.
  Future<void> synthesize(String text, String path,
      {required String engine, double pitch = 1, double rate = 1, bool bedouin = false}) async {
    if (_proven.contains(engine)) return _send(text, path, engine, pitch, rate, bedouin);
    // أول جملة بكل صوت: هون بيتحمّل المحرّك
    await CrashGuard.run('voice', () => _send(text, path, engine, pitch, rate, bedouin));
    _proven.add(engine);
  }

  Future<void> _send(String text, String path, String engine, double pitch, double rate, bool bedouin) async {
    final worker = await (_worker ??= _start().catchError((Object e) {
      _worker = null;
      throw e;
    }));
    final id = _nextId++;
    final done = _waiting[id] = Completer<void>();
    worker.send(_Job(id, text, path, engine, pitch, rate, bedouin));
    await done.future;
  }

  // ------------------------------------------------------------ جوّا الـ isolate

  static void _run(_Boot boot) {
    sherpa.initBindings();
    final phonemes = JordanianPhonemizer(Tashkeel(ByteData.sublistView(boot.tashkeel)));
    final engines = <String, sherpa.OfflineTts>{};
    final port = ReceivePort();
    boot.reply.send(port.sendPort);
    port.listen((Object? m) {
      final job = m! as _Job;
      String? error;
      try {
        final tts = engines[job.engine] ??= _open(job.engine, boot.dir);
        _speak(tts, phonemes, job);
      } catch (e) {
        error = '$e';
      }
      boot.reply.send((job.id, error));
    });
  }

  static sherpa.OfflineTts _open(String engine, String dir) {
    String f(String n) {
      final p = '$dir/$n';
      if (!File(p).existsSync()) throw StateError('ملف الصوت $n مش موجود');
      return p;
    }

    final threads = math.min(4, math.max(1, Platform.numberOfProcessors ~/ 2));
    final model = switch (engine) {
      'kareem' => sherpa.OfflineTtsModelConfig(
          vits: sherpa.OfflineTtsVitsModelConfig(model: f('kareem.onnx'), tokens: f('kareem.tokens.txt')),
          numThreads: threads,
        ),
      'nabra' => sherpa.OfflineTtsModelConfig(
          kokoro: sherpa.OfflineTtsKokoroModelConfig(
            model: f('nabra.onnx'),
            voices: f('nabra.voices.bin'),
            tokens: f('nabra.tokens.txt'),
          ),
          numThreads: threads,
        ),
      _ => throw StateError('ما في صوت اسمه $engine'),
    };
    return sherpa.OfflineTts(sherpa.OfflineTtsConfig(model: model));
  }

  /// بداية جدول الأصوات (256 صوت × 192 رقم) جوّا kareem.onnx، لهاي النسخة من الملف بالزبط.
  @visibleForTesting
  static const soundTable = 3466558, kareemSize = 18579711;

  /// صوت كريم متدرّب على الفصحى، والگاف (قهوة البدو) مش فيها، فكانت تطلع زي الهاء.
  /// بنكتب مكانها گ معمولة من أصواته هو.
  @visibleForTesting
  static Future<void> teachG(Directory dir) async {
    final model = File('${dir.path}/kareem.onnx');
    if (await model.length() != kareemSize) return;
    final ids = <String, int>{
      for (final l in await File('${dir.path}/kareem.tokens.txt').readAsLines())
        if (l.lastIndexOf(' ') > 0) l.substring(0, l.lastIndexOf(' ')): int.tryParse(l.substring(l.lastIndexOf(' ') + 1)) ?? 0,
    };
    final file = await model.open(mode: FileMode.append);
    try {
      await file.setPosition(soundTable);
      final table = await file.read(256 * soundSize);
      final g = voicedK(table, ids);
      if (g == null) return;
      await file.setPosition(soundTable + ids['ɡ']! * soundSize);
      await file.writeFrom(g);
      // لو النظام كتبها بآخر الملف بدل مكانها: بنرجّع الملف زي ما كان
      if (await file.length() != kareemSize) await file.truncate(kareemSize);
    } finally {
      await file.close();
    }
  }

  static void _speak(sherpa.OfflineTts tts, JordanianPhonemizer phonemes, _Job job) {
    final style = job.engine == 'nabra' ? PhonemeStyle.nabra : PhonemeStyle.kareem;
    final sentences = phonemes(job.text, style, bedouin: job.bedouin);
    if (sentences.isEmpty) throw StateError('ما في إشي ينحكى');
    final audio = tts.generateWithConfig(
      text: '',
      config: sherpa.OfflineTtsGenerationConfig(
        silenceScale: 0.4,
        // تغيير الطبقة تحت بيغيّر السرعة كمان، فبنعوّضها هون
        speed: job.rate / job.pitch,
        phonemeCodepoints: [for (final s in sentences) s.runes.toList()],
      ),
    );
    if (audio.samples.isEmpty) throw StateError('الصوت طلع فاضي');
    final samples = resample(audio.samples, job.pitch);
    final part = File('${job.path}.part')..parent.createSync(recursive: true);
    part.writeAsBytesSync(wav(samples, audio.sampleRate), flush: true);
    part.renameSync(job.path);
  }
}

@visibleForTesting
const soundSize = 192;

/// گ = ك + الفرق بين الأصوات المجهورة والمهموسة (د-ت، غ-خ، ز-س). null إذا صوت ناقص.
@visibleForTesting
Uint8List? voicedK(Uint8List table, Map<String, int> ids) {
  final need = ['ɡ', 'k', 'd', 't', 'ɣ', 'χ', 'z', 's'];
  if (need.any((c) => !ids.containsKey(c))) return null;
  int at(String c, int i) => table[ids[c]! * soundSize + i];
  return Uint8List.fromList([
    for (var i = 0; i < soundSize; i++)
      (at('k', i) + 0.4 * (at('d', i) - at('t', i) + at('ɣ', i) - at('χ', i) + at('z', i) - at('s', i))).round().clamp(0, 255),
  ]);
}

/// بيغيّر الطبقة: pitch=1.1 بيقصّر الموجة 10%.
@visibleForTesting
Float32List resample(Float32List x, double pitch) {
  if ((pitch - 1).abs() < 0.005) return x;
  final n = (x.length / pitch).floor();
  final y = Float32List(n);
  for (var i = 0; i < n; i++) {
    final p = i * pitch;
    final k = p.floor();
    final f = p - k;
    final a = x[math.min(k, x.length - 1)], b = x[math.min(k + 1, x.length - 1)];
    y[i] = a + (b - a) * f;
  }
  return y;
}

/// WAV 16 بت، بعلو صوت واحد لكل الحيطان.
@visibleForTesting
Uint8List wav(Float32List samples, int sampleRate) {
  var peak = 0.0;
  for (final s in samples) {
    peak = math.max(peak, s.abs());
  }
  final gain = peak < 0.001 ? 1.0 : math.min(4.0, 0.92 / peak);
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

class _Boot {
  _Boot(this.reply, this.dir, this.tashkeel);
  final SendPort reply;
  final String dir;
  final Uint8List tashkeel;
}

class _Job {
  _Job(this.id, this.text, this.path, this.engine, this.pitch, this.rate, this.bedouin);
  final int id;
  final String text, path, engine;
  final double pitch, rate;
  final bool bedouin;
}
