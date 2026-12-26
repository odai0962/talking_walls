import 'dart:async';

import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_to_text.dart';

enum HeardProblem { none, nothing, network, other }

class Heard {
  const Heard(this.text, this.problem, [this.detail]);
  final String text;
  final HeardProblem problem;
  final String? detail;
}

/// "اضغط واحكي": السمع من خدمة الموبايل نفسه (Google على أندرويد، Apple على آيفون).
/// الصوت ما بينحفظ بالتطبيق (BR-009)، بس النص بيروح لـ Claude.
class Ears {
  final SpeechToText _stt = SpeechToText();
  bool _initTried = false;
  bool ready = false;
  bool denied = false;

  /// يمكن الإذن تغيّر من الإعدادات: نجرّب من جديد.
  void askAgain() {
    denied = false;
    _initTried = false;
  }
  String? localeId;
  String _words = '';
  String? _error;
  Completer<String>? _final;

  bool get isListening => _stt.isListening;

  Future<bool> init(List<String> preferredLocales) async {
    if (ready) return true;
    if (_initTried && denied) return false;
    _initTried = true;
    try {
      ready = await _stt.initialize(
        onError: _onError,
        onStatus: (_) {},
        finalTimeout: const Duration(milliseconds: 1500),
      );
    } catch (_) {
      ready = false;
    }
    if (!ready) {
      denied = !(await _stt.hasPermission);
      return false;
    }
    localeId = await _pickLocale(preferredLocales);
    return true;
  }

  Future<String?> _pickLocale(List<String> preferred) async {
    try {
      final available = await _stt.locales();
      String norm(String s) => s.replaceAll('_', '-').toLowerCase();
      final ids = {for (final l in available) norm(l.localeId): l.localeId};
      for (final p in preferred) {
        final hit = ids[norm(p)];
        if (hit != null) return hit;
      }
      for (final e in ids.entries) {
        if (e.key.startsWith('ar')) return e.value;
      }
    } catch (_) {}
    // بعض أجهزة أندرويد ما بترجّع قائمة، بس بتقبل اللغة مباشرة
    return preferred.isNotEmpty ? preferred.first.replaceAll('-', '_') : null;
  }

  void _onError(SpeechRecognitionError e) {
    _error = e.errorMsg;
    final f = _final;
    if (f != null && !f.isCompleted) f.complete(_words);
  }

  Future<void> start() async {
    _words = '';
    _error = null;
    _final = Completer<String>();
    await _stt.listen(
      onResult: (r) {
        _words = r.recognizedWords;
        final f = _final;
        if (r.finalResult && f != null && !f.isCompleted) f.complete(_words);
      },
      listenOptions: SpeechListenOptions(
        listenMode: ListenMode.dictation,
        partialResults: true,
        cancelOnError: true,
        localeId: localeId,
        listenFor: const Duration(seconds: 40),
        pauseFor: const Duration(seconds: 10),
      ),
    );
  }

  Future<Heard> finish() async {
    try {
      await _stt.stop();
    } catch (_) {}
    final f = _final;
    final text = f == null
        ? _words
        : await f.future.timeout(const Duration(seconds: 3), onTimeout: () => _words);
    _final = null;
    final clean = text.trim();
    final err = _error ?? '';
    if (clean.isNotEmpty) return Heard(clean, HeardProblem.none);
    if (err.contains('network') || err.contains('server')) {
      return Heard('', HeardProblem.network, err);
    }
    if (err.isEmpty || err.contains('no_match') || err.contains('speech_timeout')) {
      return Heard('', HeardProblem.nothing, err);
    }
    return Heard('', HeardProblem.other, err);
  }

  Future<void> cancel() async {
    try {
      await _stt.cancel();
    } catch (_) {}
    final f = _final;
    if (f != null && !f.isCompleted) f.complete('');
    _final = null;
  }
}
