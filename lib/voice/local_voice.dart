import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../util/crash_guard.dart';
import 'engine.dart';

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
  static const speech = 4;

  Future<SendPort>? _worker;
  int _nextId = 0;
  final Set<String> _proven = {};
  final Map<int, Completer<void>> _waiting = {};

  /// كم جملة لسا بالدور.
  int get busy => _waiting.length;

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
      if (name == 'kareem') await VoiceEngine.teachG(dir);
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

  /// أول جملة بكل صوت بدها وقت (نسخ الملفات وفتح المحرّك): بنعملها قبل ما حدا يسأل.
  Future<void> prepare(String engine) async {
    if (_proven.contains(engine)) return;
    final file = File('${(await getTemporaryDirectory()).path}/first_$engine.wav');
    await synthesize('أهلين', file.path, engine: engine);
    if (await file.exists()) await file.delete();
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
    final voices = VoiceEngine(boot.dir, ByteData.sublistView(boot.tashkeel));
    final port = ReceivePort();
    boot.reply.send(port.sendPort);
    port.listen((Object? m) {
      final job = m! as _Job;
      String? error;
      try {
        final sound = voices.say(job.text, engine: job.engine, pitch: job.pitch, rate: job.rate, bedouin: job.bedouin);
        final part = File('${job.path}.part')..parent.createSync(recursive: true);
        part.writeAsBytesSync(sound, flush: true);
        part.renameSync(job.path);
      } catch (e) {
        error = '$e';
      }
      boot.reply.send((job.id, error));
    });
  }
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
