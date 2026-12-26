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
  Ears([SpeechToText? stt]) : _stt = stt ?? SpeechToText();

  final SpeechToText _stt;
  bool _initTried = false;
  bool ready = false;
  bool denied = false;

  /// يمكن الإذن تغيّر من الإعدادات: نجرّب من جديد.
  void askAgain() {
    denied = false;
    _initTried = false;
  }

  String? localeId;
  List<String> _locales = const []; // لغات تانية، إذا الموبايل ما قبل الأولى

  /// اللي انحكى بهالكبسة: خدمة السمع بتخلّص لحالها إذا الواحد سكت شوي وهو ضاغط،
  /// فبنشغّلها كمان مرة، و[_before] هو اللي انسمع قبلها.
  String _before = '', _words = '';
  bool _held = false;
  int _again = 0;
  Timer? _retry;
  DateTime _changed = DateTime.now();
  String? _error;
  Completer<String>? _final;

  bool get isListening => _stt.isListening;

  Future<bool>? _initing;

  /// كبسة وإحنا لسا عم نجهّز السمع بتستنّى نفس التجهيز: الخدمة ما بتقبل اتنين مع بعض.
  Future<bool> init(List<String> preferredLocales) =>
      _initing ??= _init(preferredLocales).whenComplete(() => _initing = null);

  Future<bool> _init(List<String> preferredLocales) async {
    if (ready) return true;
    if (_initTried && denied) return false;
    _initTried = true;
    try {
      ready = await _stt.initialize(
        onError: _onError,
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
    _locales = [
      for (final p in preferredLocales)
        if (_norm(p) != _norm(localeId ?? '')) p,
    ];
    return true;
  }

  /// الإذن موجود من قبل؟ بنجهّز السمع قبل أول كبسة، فأول كلمة ما بتضيع.
  Future<void> warmUp(List<String> preferredLocales) async {
    if (ready || _initTried) return;
    try {
      if (await _stt.hasPermission) await init(preferredLocales);
    } catch (_) {}
  }

  Future<String?> _pickLocale(List<String> preferred) async {
    try {
      // أندرويد 13 وفوق: إذا الموبايل ما عنده سمع بلا نت، هالسؤال ما بيرجع جوابه أبداً
      final available = await _stt.locales().timeout(const Duration(milliseconds: 1500));
      final ids = {for (final l in available) _norm(l.localeId): l.localeId};
      for (final p in preferred) {
        final hit = ids[_norm(p)];
        if (hit != null) return hit;
      }
      for (final e in ids.entries) {
        if (e.key.startsWith('ar')) return e.value;
      }
    } catch (_) {}
    // بعض أجهزة أندرويد ما بترجّع قائمة، بس بتقبل اللغة مباشرة
    return preferred.isNotEmpty ? preferred.first.replaceAll('-', '_') : null;
  }

  static String _norm(String s) => s.replaceAll('_', '-').toLowerCase();

  String get _all => '$_before $_words'.trim();

  void _onError(SpeechRecognitionError e) {
    if (_held) {
      if (e.errorMsg.contains('language') && _locales.isNotEmpty) {
        localeId = _locales.first;
        _locales = _locales.sublist(1);
        return _listenAgain();
      }
      // لسا ضاغط وما حكى، أو الخدمة لسا مشغولة بالكبسة اللي قبل
      if (e.errorMsg.contains('no_match') || e.errorMsg.contains('speech_timeout') || e.errorMsg.contains('busy')) {
        return _listenAgain();
      }
    }
    _error = e.errorMsg;
    _done();
  }

  void _done() {
    final f = _final;
    if (f != null && !f.isCompleted) f.complete(_all);
  }

  /// لسا ضاغط والخدمة سكّرت: بنرجع نسمع، واللي انحكى بيضل.
  void _listenAgain() {
    if (_retry?.isActive ?? false) return;
    if (_again++ >= 12) return _done();
    _before = _all;
    _words = '';
    final press = _final;
    _retry = Timer(const Duration(milliseconds: 150), () async {
      if (!_held || !identical(press, _final)) return;
      try {
        await _listen();
        if (!_held && identical(press, _final)) await _stt.stop(); // فلّت وإحنا عم نشغّلها
      } catch (e) {
        _error = '$e';
        _done();
      }
    });
  }

  Future<void> start() async {
    _before = _words = '';
    _error = null;
    _held = true;
    _again = 0;
    _retry?.cancel();
    final heard = _final = Completer<String>();
    _changed = DateTime.now();
    try {
      await _listen();
    } catch (e) {
      // ما بلّش يسمع: اللي ناطر النص ما بيستنّى عالفاضي
      _error = '$e';
      if (!heard.isCompleted) heard.complete('');
      rethrow;
    }
  }

  Future<void> _listen() async {
    await _stt.listen(
      onResult: (r) {
        if (r.recognizedWords != _words) _changed = DateTime.now();
        _words = r.recognizedWords;
        if (r.finalResult) _held ? _listenAgain() : _done();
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

  /// فلّت الزر. خدمة السمع بتتأخر لحد ما تأكّد النص، بس الكلمات بتكون وصلت من قبل:
  /// إذا [enough] عرفت الجواب منها بنمشي فوراً، وإلا بنستنّى لحد ما تبطّل تتغيّر.
  Future<Heard> finish({bool Function(String words)? enough}) async {
    final released = DateTime.now();
    _held = false;
    if (_retry?.isActive ?? false) _done(); // فلّت والخدمة مسكّرة: ما في إشي بعده ينستنّى
    _retry?.cancel();
    try {
      await _stt.stop().timeout(const Duration(seconds: 1));
    } catch (_) {}
    final f = _final;
    if (f != null) {
      String? sure;
      while (!f.isCompleted) {
        await Future.any([f.future, Future<void>.delayed(const Duration(milliseconds: 40))]);
        if (!identical(f, _final)) break; // انلغى
        final now = DateTime.now(), waited = now.difference(released), quiet = now.difference(_changed);
        if (waited > const Duration(seconds: 3)) break;
        final all = _all;
        if (all.isEmpty) continue;
        if (sure != all && (enough?.call(all) ?? false)) sure = all;
        if (settled(waited, quiet, sure: sure == all)) break;
      }
    }
    final text = f != null && f.isCompleted ? await f.future : _all;
    // مشينا قبل ما الخدمة تخلص: بنلغيها، وإلا الكبسة الجاي بتلاقيها مشغولة أو بيوصلها كلام قديم
    if (f != null && !f.isCompleted) unawaited(_stt.cancel().catchError((Object _) {}));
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

  /// الكلمات خلص ما عادت تتغيّر؟
  static bool settled(Duration waited, Duration quiet, {required bool sure}) => sure
      ? waited >= const Duration(milliseconds: 220) && quiet >= const Duration(milliseconds: 220)
      : waited >= const Duration(milliseconds: 600) && quiet >= const Duration(milliseconds: 700);

  Future<void> cancel() async {
    _held = false;
    _retry?.cancel();
    try {
      await _stt.cancel();
    } catch (_) {}
    final f = _final;
    if (f != null && !f.isCompleted) f.complete('');
    _final = null;
  }
}
