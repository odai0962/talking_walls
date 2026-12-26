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
import '../voice/studio.dart';
import 'envelope.dart';
import 'pcm.dart';
import 'scene.dart';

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

  /// بنات النافورة: مين بيحكي وشو بتعمل بكل لحظة. فاضي = متكلّم واحد.
  List<SceneTurn> turns = const [];
}

class TtsUnavailable implements Exception {
  TtsUnavailable(this.message);
  final String message;
  @override
  String toString() => message;
}

/// تحويل نص لصوت: أول إشي الجملة المسجّلة من قبل (assets/voice/said)، وإذا الكلام جديد
/// الصوت المجاني جوّا التطبيق (LocalVoice)، وإذا ما زبط خدمة الموبايل (الكود الأصلي بـ TtsSynth).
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
    final key = voice.said != null ? '${voice.said}|$useLocal|$text' : useLocal ? lineKey(text, voice) : _hash('$text|${voice.cacheKey}');
    return _inflight.putIfAbsent(key, () async {
      try {
        _keepDir ??= Directory('${(await getApplicationSupportDirectory()).path}/tts');
        _tempDir ??= await getTemporaryDirectory();
        final recorded = await _recorded(text, voice);
        if (recorded != null) return recorded;
        final dir = keep ? _keepDir! : _tempDir!;
        final path = '${dir.path}/tts_${useLocal ? lineKey(text, voice) : _hash('$text|${voice.cacheKey}')}.wav';
        if (keep && await File(path).exists()) return path;
        if (useLocal) {
          try {
            await local
                .synthesize(text, path,
                    engine: voice.engine,
                    pitch: voice.enginePitch,
                    rate: voice.engineRate,
                    bedouin: voice.bedouin)
                .timeout(Duration(seconds: 60 + 30 * local.busy));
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

  /// الجمل المسجّلة من قبل: أصوات معمولة على الكمبيوتر (tools/voices).
  static const saidDir = 'assets/voice/said/';

  /// الجمل المعمولة بصوت إنسان حقيقي (بموافقته): بالمجلد الخاص، وما بترفع على GitHub.
  static const privateVoices = {'husam'};

  static String saidAsset(String text, String said) =>
      '${privateVoices.contains(said) ? realDir : saidDir}${saidKey(text, said)}.wav';

  static String saidKey(String text, String said) => _hash('$text|$said');

  Future<String?> _recorded(String text, VoiceSpec voice) async {
    if (voice.said == null) return null;
    final asset = saidAsset(text, voice.said!);
    try {
      _lines ??= (await AssetManifest.loadFromAssetBundle(rootBundle)).listAssets().toSet();
      if (!_lines!.contains(asset)) return null;
      final data = await rootBundle.load(asset);
      final bytes = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
      // بصمة الملف بالاسم: إذا التسجيل تغيّر بنسخة جديدة، ما بنسمع القديم
      final path = '${_tempDir!.path}/said_${_hashBytes(bytes)}.wav';
      if (!await File(path).exists()) await compute(_unpack, (bytes, path));
      lastVoice = voice.said;
      return path;
    } catch (e) {
      debugPrint('[walls] جملة مسجّلة: $e');
    }
    return null;
  }

  /// اسم ملف الجملة اللي الموبايل بيعملها: إذا تغيّر النص أو الصوت بيتغيّر.
  static String lineKey(String text, VoiceSpec voice) => _hash('$text|${voice.localKey}');

  static Set<String>? _lines;

  static String _hash(String s) => _hashBytes(utf8.encode(s));

  static String _hashBytes(List<int> bytes) {
    // FNV-1a 64 bit (ثابت بين التشغيلات، بعكس hashCode)
    var h = 0xcbf29ce484222325;
    for (final b in bytes) {
      h ^= b;
      h *= 0x100000001b3; // الضرب بيلف تلقائياً على 64 بت
    }
    return h.toRadixString(16).replaceAll('-', 'n');
  }
}

/// بيفك الجملة المضغوطة (IMA ADPCM) لملف WAV عادي: كل مشغّل بيفهمه.
void _unpack((Uint8List, String) job) {
  final (bytes, path) = job;
  final pcm = Pcm.fromWav(bytes) ?? (throw StateError('ملف صوت مش مفهوم'));
  final part = File('$path.part')..writeAsBytesSync(wav(pcm.samples, pcm.rate), flush: true);
  part.renameSync(path);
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

  final Map<String, VoiceClip> _scenes = {};
  static const _letGo = 'assets/voice/let_go.wav', _hold = 'assets/voice/hold.wav';

  /// جواب وحدة من البنات: بصوتها، وإيدها بتتحرك وهي بتحكي.
  Future<VoiceClip> resolveReply(LineSpec line, VoiceSpec voice, int figure, {bool keep = true}) async {
    final clip = await resolve(line, voice, keep: keep);
    if (clip.filePath == null) return clip;
    final out = clip.filePath!.replaceFirst(RegExp(r'\.wav$'), '_$figure.wav');
    final (envelope, turns) = await compute(_makeScene, (
      [([figure], Gesture.answer, [clip.filePath!])],
      const <Uint8List>[],
      out,
    ));
    return VoiceClip.file(out, envelope, text: line.text)..turns = turns;
  }

  /// كذا وحدة بيحكوا ورا بعض، وبالآخر كلهم مع بعض. [first]: مين بتبلّش.
  Future<VoiceClip> resolveScene(List<FigureSpec> figures, LineSpec? together, int first) async {
    final key = '$first|${figures.map((f) => '${f.line.text}|${f.voice.said}|${f.voice.localKey}|${f.gesture.name}').join('|')}|${together?.text}|${tts.localProblem == null}';
    final ready = _scenes[key];
    if (ready != null && await File(ready.filePath!).exists()) return ready;
    final paths = <(List<int>, Gesture, List<String>)>[];
    for (var k = 0; k < figures.length; k++) {
      final i = (first + k) % figures.length, f = figures[i];
      paths.add(([i], f.gesture, [(await resolve(f.line, f.voice)).filePath!]));
    }
    if (together != null && !together.isEmpty) {
      paths.add((
        [for (var i = 0; i < figures.length; i++) i],
        Gesture.push,
        [for (final f in figures) (await resolve(together, f.voice)).filePath!],
      ));
    }
    final metal = <Uint8List>[];
    for (final a in const [_letGo, _hold]) {
      try {
        metal.add((await rootBundle.load(a)).buffer.asUint8List());
      } catch (_) {} // بلا صوت الحديد عادي
    }
    final out = '${(await getTemporaryDirectory()).path}/scene_${Tts._hash(key)}.wav';
    final (envelope, turns) = await compute(_makeScene, (paths, metal, out));
    return _scenes[key] = VoiceClip.file(out, envelope, text: [for (final f in figures) f.line.text].join(' '))..turns = turns;
  }
}

(Envelope, List<SceneTurn>) _makeScene((List<(List<int>, Gesture, List<String>)>, List<Uint8List>, String) job) {
  final (paths, metal, out) = job;
  Pcm read(Uint8List b) => Pcm.fromWav(b) ?? (throw StateError('ملف صوت مش مفهوم'));
  final scene = Scene.build(
    [for (final (who, act, files) in paths) ScenePart(who, act, [for (final f in files) read(File(f).readAsBytesSync())])],
    letGo: metal.length == 2 ? read(metal[0]) : null,
    hold: metal.length == 2 ? read(metal[1]) : null,
  );
  File(out).writeAsBytesSync(wav(scene.sound.samples, scene.sound.rate), flush: true);
  return (scene.envelope, scene.turns);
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

  /// بنات النافورة: مين عم بتحكي أو بتتحرك هلق (شوف actsAt).
  List<double> get acts {
    final c = _clip;
    if (c == null || c.turns.isEmpty || _player.processingState == ProcessingState.completed) return const [];
    return actsAt(c.turns, _player.position.inMicroseconds / 1e6, mouth);
  }

  Duration get pausedAt => _lastPosition;

  Future<void> dispose() => _player.dispose();
}
