import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';

import '../config/wall_config.dart';
import '../util/crash_guard.dart';
import '../voice/local_voice.dart';
import 'envelope.dart';

/// صوت جاهز للتشغيل مع علو صوته.
class VoiceClip {
  VoiceClip.asset(this.assetPath, this.envelope, {this.text}) : filePath = null;
  VoiceClip.file(this.filePath, this.envelope, {this.text}) : assetPath = null;

  final String? assetPath;
  final String? filePath;

  /// شو بينحكى فيه (إذا معروف).
  final String? text;

  /// null يعني بنحسبه تقريبي بعد ما نعرف طول الصوت.
  Envelope? envelope;
}

class TtsUnavailable implements Exception {
  TtsUnavailable(this.message);
  final String message;
  @override
  String toString() => message;
}

/// تحويل نص لصوت: أول إشي الصوت المجاني جوّا التطبيق (LocalVoice)، وإذا ما زبط
/// بنرجع لخدمة الموبايل (الكود الأصلي بـ TtsSynth).
/// الجمل الثابتة بتنحفظ على الموبايل، فبتشتغل بعدين حتى بدون نت.
class Tts {
  static const _channel = MethodChannel('talking_walls/tts');

  final LocalVoice local = LocalVoice();
  String? lastVoice;

  /// ليش الصوت المحلي ما اشتغل (بشاشة المطوّر).
  String? localProblem;
  Directory? _keepDir;
  Directory? _tempDir;
  final Map<String, Future<String>> _inflight = {};

  Future<List<Map<String, dynamic>>> voices() async {
    final list = await _channel.invokeMethod<List<dynamic>>('voices') ?? const [];
    return [for (final v in list) Map<String, dynamic>.from(v as Map)];
  }

  /// حالة خدمة الصوت: المحرّك، وفي صوت عربي منزّل ولا لا.
  Future<Map<String, dynamic>> status() async {
    final m = await _channel
        .invokeMethod<Map<dynamic, dynamic>>('status')
        .timeout(const Duration(seconds: 10));
    return Map<String, dynamic>.from(m ?? const {});
  }

  /// احتياط: بيحكي النص مباشرة (بدون ملف). بيرجّع true إذا خلص منيح.
  Future<bool> speak(String text, VoiceSpec voice) async {
    try {
      final ok = await _channel.invokeMethod<bool>('speak', {
        'text': text,
        'language': voice.language,
        'voices': voice.voices,
        'pitch': voice.pitch,
        'rate': voice.rate,
      }).timeout(Duration(milliseconds: 10000 + text.length * 160));
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> stopSpeaking() async {
    try {
      await _channel.invokeMethod<void>('stop');
    } catch (_) {}
  }

  /// المستخدم كبس "جرّب الصوت": بنعطي الصوت المحلي فرصة تانية.
  Future<void> retryLocal() async {
    localProblem = null;
    await CrashGuard.reset('voice');
  }

  /// بيرجّع مسار ملف WAV. keep=true للجمل الثابتة (بتنحفظ)، false لردود أبو حسام.
  Future<String> synthesize(String text, VoiceSpec voice, {bool keep = true}) {
    final useLocal = voice.isLocal && localProblem == null;
    final key = _hash('$text|${useLocal ? voice.localKey : voice.cacheKey}');
    return _inflight.putIfAbsent(key, () async {
      try {
        _keepDir ??= Directory('${(await getApplicationSupportDirectory()).path}/tts');
        _tempDir ??= await getTemporaryDirectory();
        final dir = keep ? _keepDir! : _tempDir!;
        final path = '${dir.path}/tts_$key.wav';
        if (keep && await File(path).exists()) return path;
        if (useLocal) {
          try {
            await local
                .synthesize(text, path,
                    engine: voice.engine,
                    pitch: voice.enginePitch,
                    rate: voice.engineRate,
                    bedouin: voice.bedouin)
                .timeout(const Duration(seconds: 60));
            lastVoice = voice.engine;
            return path;
          } catch (e) {
            // من هون ورايح بنستخدم صوت الموبايل، بدل ما نستنّى الغلط كل مرة
            localProblem = '$e';
            debugPrint('[walls] الصوت المحلي: $e');
            return await synthesize(text, voice, keep: keep);
          }
        }
        final res = await _channel.invokeMethod<Map<dynamic, dynamic>>('synthesize', {
          'text': text,
          'path': path,
          'language': voice.language,
          'voices': voice.voices,
          'pitch': voice.pitch,
          'rate': voice.rate,
        }).timeout(const Duration(seconds: 25)); // الكود الأصلي إله وقت أقصى أقصر، هاد احتياط
        lastVoice = res?['voice'] as String?;
        return res?['path'] as String? ?? path;
      } on PlatformException catch (e) {
        throw TtsUnavailable(e.message ?? e.code);
      } on TimeoutException {
        throw TtsUnavailable('صوت الموبايل ما ردّ');
      } finally {
        // ما بنخلّي الطلب معلّق بالذاكرة؛ الملف نفسه هو الكاش
        // (بدون ما نرجّع الـ Future المشطوب، وإلا خطأه بيطلع "unhandled")
        unawaited(Future<void>.delayed(Duration.zero, () {
          _inflight.remove(key);
        }));
      }
    });
  }

  static String _hash(String s) {
    // FNV-1a 64 bit (ثابت بين التشغيلات، بعكس hashCode)
    var h = 0xcbf29ce484222325;
    for (final b in utf8.encode(s)) {
      h ^= b;
      h *= 0x100000001b3; // الضرب بيلف تلقائياً على 64 بت
    }
    return h.toRadixString(16).replaceAll('-', 'n');
  }
}

/// دالة عامة (مش closure) عشان تنبعت لـ isolate تاني بأمان.
Envelope? _envelopeFromWav(Uint8List bytes) => Envelope.fromWav(bytes);

/// بيحوّل جملة (ملف أو نص) لـ VoiceClip، مع كاش.
class LineResolver {
  LineResolver(this.tts);

  final Tts tts;
  final Map<String, VoiceClip> _assetClips = {};
  final Map<String, Envelope?> _fileEnvelopes = {};

  Future<VoiceClip> resolve(LineSpec line, VoiceSpec voice, {bool keep = true}) async {
    final audio = line.audio;
    if (audio != null) {
      final cached = _assetClips[audio];
      if (cached != null) return cached;
      Envelope? env;
      if (audio.toLowerCase().endsWith('.wav')) {
        final bytes = (await rootBundle.load(audio)).buffer.asUint8List();
        env = await compute(_envelopeFromWav, bytes);
      }
      return _assetClips[audio] = VoiceClip.asset(audio, env, text: line.text);
    }
    final text = line.text?.trim() ?? '';
    if (text.isEmpty) throw TtsUnavailable('جملة فاضية');
    final path = await tts.synthesize(text, voice, keep: keep);
    if (keep && _fileEnvelopes.containsKey(path)) {
      return VoiceClip.file(path, _fileEnvelopes[path], text: text);
    }
    final bytes = await File(path).readAsBytes();
    final env = await compute(_envelopeFromWav, bytes);
    if (keep) _fileEnvelopes[path] = env;
    return VoiceClip.file(path, env, text: text);
  }
}

/// النص [text] بياخد [total]: بهاي اللحظة [at] وصلنا لـ [word]؟ من قبلها بنص ثانية لبعدها بثانية ونص.
@visibleForTesting
bool mentions(String text, String word, Duration total, Duration at) {
  if (text.isEmpty) return false;
  final now = at.inMilliseconds / 1000;
  for (var i = text.indexOf(word); i >= 0; i = text.indexOf(word, i + 1)) {
    final t = total.inMilliseconds / 1000 * i / text.length;
    if (now > t - 0.5 && now < t + 1.5) return true;
  }
  return false;
}

/// مشغّل صوت لحيط واحد. بيتذكر وين وقف (FR-005: بيكمل من وين وقف).
class VoicePlayer {
  final AudioPlayer _player = AudioPlayer();
  VoiceClip? _clip;
  Duration _lastPosition = Duration.zero;

  VoiceClip? get clip => _clip;

  bool get isPlaying =>
      _player.playing && _player.processingState != ProcessingState.completed;

  bool get isLoaded => _clip != null;

  Stream<void> get completed => _player.processingStateStream
      .where((s) => s == ProcessingState.completed)
      .map((_) {});

  Duration get position => _player.position;

  Future<void> load(VoiceClip clip) async {
    await _player.stop();
    _clip = clip;
    final duration = clip.assetPath != null
        ? await _player.setAsset(clip.assetPath!)
        : await _player.setFilePath(clip.filePath!);
    clip.envelope ??= Envelope.simulated(duration ?? const Duration(seconds: 5));
  }

  Future<void> playFromStart() async {
    await _player.seek(Duration.zero);
    unawaited(_player.play());
  }

  Future<void> resume() async {
    if (_player.processingState == ProcessingState.completed) {
      await _player.seek(Duration.zero);
    }
    unawaited(_player.play());
  }

  Future<void> pause() async {
    _lastPosition = _player.position;
    await _player.pause();
  }

  Future<void> stop() async {
    await _player.stop();
  }

  /// فتحة التم هلق (0..1).
  double get mouth {
    final env = _clip?.envelope;
    if (env == null || !isPlaying) return 0;
    return env.at(_player.position);
  }

  /// عم بيحكي هالكلمة هلق (أو قبلها بشوي)؟ المكان تقريبي: من مكان الكلمة بالنص.
  bool isSaying(String word) {
    final c = _clip;
    final total = c?.envelope?.duration;
    if (c?.text == null || total == null || !isPlaying) return false;
    return mentions(c!.text!, word, total, _player.position);
  }

  Duration get pausedAt => _lastPosition;

  Future<void> dispose() => _player.dispose();
}
