import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

import 'jordanian.dart';
import 'studio.dart';
import 'tashkeel.dart';

/// بيعمل الصوت من النص. بلا Flutter، فبيشتغل بالتطبيق وبالكمبيوتر (tools/make_lines.dart) نفس الإشي بالزبط.
class VoiceEngine {
  VoiceEngine(this.dir, ByteData tashkeel, {String? library}) : _phonemes = JordanianPhonemizer(Tashkeel(tashkeel)) {
    sherpa.initBindings(library);
  }

  /// مجلد ملفات الأصوات.
  final String dir;
  final JordanianPhonemizer _phonemes;
  final _engines = <String, sherpa.OfflineTts>{};

  /// ملف WAV جاهز. pitch أقل من 1 = صوت أعرض (ختيار)، أكتر من 1 = أنعم.
  Uint8List say(String text, {required String engine, double pitch = 1, double rate = 1, bool bedouin = false}) {
    final tts = _engines[engine] ??= _open(engine, dir);
    final style = engine == 'nabra' ? PhonemeStyle.nabra : PhonemeStyle.kareem;
    final sentences = _phonemes(text, style, bedouin: bedouin);
    if (sentences.isEmpty) throw StateError('ما في إشي ينحكى');
    final audio = tts.generateWithConfig(
      text: '',
      config: sherpa.OfflineTtsGenerationConfig(
        silenceScale: 0.4,
        // تغيير الطبقة تحت بيغيّر السرعة كمان، فبنعوّضها هون
        speed: rate / pitch,
        phonemeCodepoints: [for (final s in sentences) s.runes.toList()],
      ),
    );
    if (audio.samples.isEmpty) throw StateError('الصوت طلع فاضي');
    return wav(finish(resample(audio.samples, pitch), audio.sampleRate), audio.sampleRate);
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
  static const soundTable = 3466558, kareemSize = 18579711;

  /// صوت كريم متدرّب على الفصحى، والگاف (قهوة البدو) مش فيها، فكانت تطلع زي الهاء.
  /// بنكتب مكانها گ معمولة من أصواته هو.
  static Future<void> teachG(Directory dir) async {
    final model = File('${dir.path}/kareem.onnx');
    if (await model.length() != kareemSize) return;
    final ids = <String, int>{
      for (final l in await File('${dir.path}/kareem.tokens.txt').readAsLines())
        if (l.lastIndexOf(' ') > 0)
          l.substring(0, l.lastIndexOf(' ')): int.tryParse(l.substring(l.lastIndexOf(' ') + 1)) ?? 0,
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
}

const soundSize = 192;

/// گ = ك + الفرق بين الأصوات المجهورة والمهموسة (د-ت، غ-خ، ز-س). null إذا صوت ناقص.
Uint8List? voicedK(Uint8List table, Map<String, int> ids) {
  final need = ['ɡ', 'k', 'd', 't', 'ɣ', 'χ', 'z', 's'];
  if (need.any((c) => !ids.containsKey(c))) return null;
  int at(String c, int i) => table[ids[c]! * soundSize + i];
  return Uint8List.fromList([
    for (var i = 0; i < soundSize; i++)
      (at('k', i) + 0.4 * (at('d', i) - at('t', i) + at('ɣ', i) - at('χ', i) + at('z', i) - at('s', i))).round().clamp(
        0,
        255,
      ),
  ]);
}
