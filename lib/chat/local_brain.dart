import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:llamadart/llamadart.dart';
import 'package:path_provider/path_provider.dart';

import '../config/wall_config.dart' show BrainSpec;
import '../util/crash_guard.dart';
import 'claude.dart' show ChatTurn;
import 'knowledge.dart';

enum BrainState { checking, missing, downloading, verifying, loading, ready, failed }

/// عقل الحيطان المجاني: نموذج لغة صغير (Jais 3، ‏0.9B، رخصة Apache 2.0) بيشتغل
/// جوّا الموبايل. بينزل مرة وحدة بس، وبعدها ولا كلمة بتطلع من الموبايل.
class LocalBrain extends ChangeNotifier {
  LocalBrain(this.spec);

  final BrainSpec spec;

  BrainState state = BrainState.checking;
  int received = 0;
  String? error;

  LlamaEngine? _engine;
  HttpClient? _http;
  bool _cancelled = false;
  bool _disposed = false;
  Future<void> _busy = Future.value();

  bool get isReady => state == BrainState.ready;
  double get progress => spec.bytes == 0 ? 0 : (received / spec.bytes).clamp(0.0, 1.0);

  void _set(BrainState s, [String? e]) {
    if (_disposed) return;
    state = s;
    error = e;
    notifyListeners();
  }

  Future<File> _file() async {
    final dir = Directory('${(await getApplicationSupportDirectory()).path}/brain');
    await dir.create(recursive: true);
    return File('${dir.path}/${spec.sha256.substring(0, 12)}.gguf');
  }

  /// أول ما يفتح التطبيق: إذا النموذج نازل من قبل بيتحمّل، وإذا لأ بنستنّى موافقة المستخدم.
  Future<void> prepare() async {
    try {
      final file = await _file();
      if (await file.exists()) return await _load(file);
      final part = File('${file.path}.part');
      received = await part.exists() ? await part.length() : 0;
      _set(BrainState.missing);
    } catch (e) {
      _set(BrainState.failed, '$e');
    }
  }

  /// تنزيل بيكمّل من وين وقف إذا النت قطع.
  Future<void> download() async {
    if (state == BrainState.downloading || state == BrainState.verifying || state == BrainState.loading || isReady) return;
    _cancelled = false;
    _set(BrainState.downloading);
    try {
      await CrashGuard.reset('brain');
      final file = await _file();
      final part = File('${file.path}.part');
      if (!await file.exists()) {
        for (var tries = 0;; tries++) {
          try {
            await _fetch(part);
            break;
          } on IOException {
            // انقطاع قصير: بنكمّل من نفس المكان
            if (_cancelled || tries >= 4) rethrow;
            await Future<void>.delayed(Duration(seconds: 2 << tries));
          } on TimeoutException {
            if (_cancelled || tries >= 4) rethrow;
          }
        }
        if (_cancelled) return _set(BrainState.missing);
        _set(BrainState.verifying);
        final hash = await compute(_sha256Of, part.path);
        if (hash != spec.sha256) {
          await part.delete();
          received = 0;
          return _set(BrainState.failed, 'الملف نزل ناقص أو غلط، جرّب كمان مرة');
        }
        await part.rename(file.path);
      }
      await _load(file);
    } catch (e) {
      _set(_cancelled ? BrainState.missing : BrainState.failed, _cancelled ? null : _reason(e));
    } finally {
      _http?.close(force: true);
      _http = null;
    }
  }

  void cancelDownload() {
    if (state != BrainState.downloading) return;
    _cancelled = true;
    _http?.close(force: true);
  }

  static String _reason(Object e) => switch (e) {
        SocketException() || HttpException() || TimeoutException() => 'النت قطع. اكبس كمان مرة وبكمّل من وين وقف.',
        FileSystemException() => 'ما في مساحة كافية على الموبايل (بده حوالي ٧٠٠ ميجا).',
        _ => '$e',
      };

  Future<void> _fetch(File part) async {
    var have = await part.exists() ? await part.length() : 0;
    if (have > spec.bytes) {
      await part.delete();
      have = 0;
    }
    received = have;
    if (have == spec.bytes) return;
    final http = _http = HttpClient()..connectionTimeout = const Duration(seconds: 20);
    final req = await http.getUrl(Uri.parse(spec.url));
    if (have > 0) req.headers.set(HttpHeaders.rangeHeader, 'bytes=$have-');
    final res = await req.close();
    if (res.statusCode != 200 && res.statusCode != 206) throw HttpException('رد السيرفر ${res.statusCode}');
    if (res.statusCode == 200) have = 0; // السيرفر ما بيكمّل، فمن الأول
    received = have;
    final out = await part.open(mode: have == 0 ? FileMode.write : FileMode.append);
    try {
      var shown = received;
      await for (final chunk in res.timeout(const Duration(seconds: 40))) {
        if (_cancelled) return;
        await out.writeFrom(chunk);
        received += chunk.length;
        if (received - shown > 2 << 20) {
          shown = received;
          notifyListeners();
        }
      }
    } finally {
      await out.close();
    }
    if (received < spec.bytes) throw const HttpException('انقطع التنزيل');
  }

  static Future<String> _sha256Of(String path) async => (await sha256.bind(File(path).openRead()).first).toString();

  Future<void> _load(File file) async {
    _set(BrainState.loading);
    try {
      await CrashGuard.run('brain', () async {
        final engine = _engine = await LlamaEngine.load(
          LlamaModel(ModelSource.parse(file.path)),
          params: ModelParams(
            contextSize: 2048,
            gpuLayers: 0,
            preferredBackend: GpuBackend.cpu,
            numberOfThreads: Platform.numberOfProcessors >= 6 ? 4 : 2,
          ),
        );
        // كلمة وحدة عشان نتأكد إنه بيحسب، مش بس بيتحمّل
        await engine.create(
          [LlamaChatMessage.fromText(role: LlamaChatRole.user, text: 'مرحبا')],
          enableThinking: false,
          params: const GenerationParams(maxTokens: 1),
        ).drain<void>();
      });
      if (_disposed) {
        await _engine?.dispose();
        return;
      }
      _set(BrainState.ready);
    } on EngineBlocked {
      _set(BrainState.failed, 'عقل الحيطان ما ناسب هالموبايل. الحيطان بتضل ترد على الأسئلة اللي حافظتها.');
    } catch (e) {
      _set(BrainState.failed, 'النموذج ما اشتغل على هالموبايل: $e');
    }
  }

  Knowledge? _warm;

  /// قراءة شخصية الحيط بتاخد وقت على الموبايل (أول سؤال بس)، فبنعملها وهو عم
  /// يحكي قصته أو بيسلّم، قبل ما حدا يسأل.
  Future<void> warmUp(Knowledge knowledge) async {
    if (!isReady || identical(_warm, knowledge)) return;
    try {
      await _generate(knowledge, _messages(knowledge, const [], const [], 'مرحبا'), maxTokens: 1);
    } catch (e) {
      debugPrint('[walls] تحضير النموذج: $e');
    }
  }

  static List<LlamaChatMessage> _messages(
      Knowledge knowledge, List<ChatTurn> history, List<(String, String)> examples, String userText) {
    final messages = <LlamaChatMessage>[];
    void add(LlamaChatRole role, String text) => messages.add(LlamaChatMessage.fromText(role: role, text: text));
    add(LlamaChatRole.system, knowledge.persona);
    // مثال ثابت أول إشي عشان يمسك اللهجة، بعدين الأجوبة القريبة، بعدين المحادثة
    for (final (q, a) in [('كيف يومك؟', knowledge.styleSample), ...examples]) {
      add(LlamaChatRole.user, q);
      add(LlamaChatRole.assistant, a);
    }
    for (final t in history) {
      add(t.role == 'user' ? LlamaChatRole.user : LlamaChatRole.assistant, t.text);
    }
    add(LlamaChatRole.user, userText);
    return messages;
  }

  /// طلب واحد كل مرة، وبيوقف بعد جملتين أو لما يخلص الوقت.
  Future<String> _generate(Knowledge knowledge, List<LlamaChatMessage> messages,
      {required int maxTokens, Duration? timeout}) async {
    final engine = _engine;
    if (engine == null) return '';
    final before = _busy;
    final done = Completer<void>();
    _busy = done.future;
    final out = StringBuffer();
    try {
      await before;
      _warm = knowledge;
      final clock = Stopwatch()..start();
      final stream = engine.create(
        messages,
        enableThinking: false,
        params: GenerationParams(
          maxTokens: maxTokens,
          temp: 0.5,
          topK: 40,
          topP: 0.9,
          penalty: 1.1,
          stopSequences: const ['\n'],
        ),
      );
      try {
        await for (final chunk in timeout == null ? stream : stream.timeout(timeout)) {
          out.write(chunk.text);
          if (timeout != null && clock.elapsed > timeout) break;
          if (_twoSentences.hasMatch(out.toString())) break;
        }
      } on TimeoutException {
        debugPrint('[walls] النموذج تأخر');
      }
      debugPrint('[walls] النموذج (${clock.elapsedMilliseconds}ms): $out');
    } finally {
      done.complete();
    }
    return out.toString();
  }

  /// جواب الحيط، أو null إذا النموذج ما طلّع إشي بينفع.
  Future<String?> reply({
    required Knowledge knowledge,
    required List<ChatTurn> history,
    required List<(String, String)> examples,
    required String userText,
    required Duration timeout,
  }) async {
    if (!isReady) return null;
    final raw = await _generate(knowledge, _messages(knowledge, history, examples, userText),
        maxTokens: 64, timeout: timeout);
    final clean = cleanReply(raw);
    if (clean == null || knowledge.isForbidden(clean) || knowledge.leaksPersona(clean)) return null;
    return clean;
  }

  static final _twoSentences = RegExp(r'[^.!?؟…]{3,}[.!?؟…]+\s*[^.!?؟…]{3,}[.!?؟…]');

  @override
  void dispose() {
    _disposed = true;
    _cancelled = true;
    _http?.close(force: true);
    unawaited(_engine?.dispose());
    super.dispose();
  }
}
