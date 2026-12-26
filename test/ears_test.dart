// "اضغط واحكي" مع خدمة سمع مزيّفة بتتصرّف مثل أندرويد: بتسكّر لحالها، وبتنشغل، وبتسكت.
// ignore_for_file: depend_on_referenced_packages
import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'package:speech_to_text_platform_interface/speech_to_text_platform_interface.dart';
import 'package:talking_walls/chat/ears.dart';

class _Phone extends SpeechToTextPlatform {
  int inits = 0;
  final List<String?> listens = [];
  bool _open = false;
  bool localesHang = false, stopHangs = false;
  List<String> known = ['ar_JO:Arabic', 'en_US:English'];

  /// شو بيصير أول ما نفتح السمع كل مرة.
  void Function(int time)? onListen;

  @override
  Future<bool> hasPermission() async => true;

  @override
  Future<bool> initialize({debugLogging = false, List<SpeechConfigOption>? options}) async {
    inits++;
    await Future<void>.delayed(const Duration(milliseconds: 30));
    return true;
  }

  @override
  Future<List<dynamic>> locales() => localesHang ? Completer<List<dynamic>>().future : Future.value(known);

  @override
  Future<bool> listen({
    String? localeId,
    partialResults = true,
    onDevice = false,
    int listenMode = 0,
    sampleRate = 0,
    SpeechListenOptions? options,
  }) async {
    if (_open) return false;
    _open = true;
    listens.add(localeId);
    onStatus?.call('listening');
    final n = listens.length;
    Timer(const Duration(milliseconds: 20), () => onListen?.call(n));
    return true;
  }

  void hear(String words, {bool last = false}) {
    onTextRecognition?.call(jsonEncode({
      'resultType': last ? 2 : 0,
      'finalResult': last,
      'alternates': [
        {'recognizedWords': words, 'confidence': 0.9},
      ],
    }));
    if (last) _close('done');
  }

  void fail(String error) {
    _close('doneNoResult');
    onError?.call(jsonEncode({'errorMsg': error, 'permanent': true}));
  }

  void _close(String done) {
    if (!_open) return;
    _open = false;
    onStatus?.call('notListening');
    onStatus?.call(done);
  }

  @override
  Future<void> stop() async {
    if (stopHangs) await Completer<void>().future;
    _close('doneNoResult');
  }

  @override
  Future<void> cancel() async => _close('doneNoResult');
}

void main() {
  const locales = ['ar-JO', 'ar-SA'];
  Future<void> wait(int ms) => Future<void>.delayed(Duration(milliseconds: ms));

  Future<(Ears, _Phone)> ready([void Function(_Phone p)? setUp]) async {
    final phone = _Phone();
    setUp?.call(phone);
    SpeechToTextPlatform.instance = phone;
    final ears = Ears(SpeechToText.withMethodChannel());
    expect(await ears.init(locales), isTrue);
    return (ears, phone);
  }

  test('بيرد أول ما يعرف الجواب، بلا ما يستنّى الخدمة تأكّد', () async {
    final (ears, phone) = await ready();
    await ears.start();
    phone.hear('مين رسمك');
    await wait(300);
    final clock = Stopwatch()..start();
    final heard = await ears.finish(enough: (w) => w == 'مين رسمك');
    expect(heard.text, 'مين رسمك');
    expect(clock.elapsedMilliseconds, lessThan(500));
  });

  test('سكت شوي وهو ضاغط: بنرجع نسمع، والكلام اللي قبل السكتة ما بيضيع', () async {
    final (ears, phone) = await ready();
    await ears.start();
    phone.hear('يا عمي', last: true);
    await wait(250);
    expect(phone.listens.length, 2);
    phone.hear('مين رسمك');
    final heard = await ears.finish(enough: (_) => true);
    expect(heard.text, 'يا عمي مين رسمك');
  });

  test('فكّر قبل ما يحكي: الخدمة ملّت، وإحنا رجعنا نسمع', () async {
    final (ears, phone) = await ready();
    await ears.start();
    phone.fail('error_speech_timeout');
    await wait(250);
    phone.fail('error_no_match');
    await wait(250);
    phone.hear('كيفك');
    expect((await ears.finish(enough: (_) => true)).text, 'كيفك');
    expect(phone.listens.length, 3);
  });

  test('الخدمة مشغولة بالكبسة اللي قبل: بنجرّب كمان مرة', () async {
    final (ears, phone) = await ready((p) => p.onListen = (n) => n == 1 ? p.fail('error_busy') : p.hear('مرحبا'));
    await ears.start();
    await wait(300);
    expect((await ears.finish(enough: (_) => true)).text, 'مرحبا');
  });

  test('الموبايل ما بيعرف العربي الأردني: بنجرّب اللغة اللي بعدها', () async {
    final (ears, phone) = await ready((p) => p.onListen = (n) => n == 1 ? p.fail('error_language_not_supported') : p.hear('مرحبا'));
    await ears.start();
    await wait(300);
    expect(phone.listens, ['ar_JO', 'ar-SA']);
    expect((await ears.finish(enough: (_) => true)).text, 'مرحبا');
  });

  test('بلا نت: بيقول عن النت، وما بيضل يحاول', () async {
    final (ears, phone) = await ready();
    await ears.start();
    phone.fail('error_network');
    await wait(250);
    expect(phone.listens.length, 1);
    expect((await ears.finish()).problem, HeardProblem.network);
  });

  test('فلّت والخدمة مسكّرة وما انحكى إشي: ما بنستنّى عالفاضي', () async {
    final (ears, phone) = await ready();
    await ears.start();
    phone.fail('error_no_match');
    final clock = Stopwatch()..start();
    expect((await ears.finish()).problem, HeardProblem.nothing);
    expect(clock.elapsedMilliseconds, lessThan(200));
    await wait(250);
    expect(phone.listens.length, 1);
  });

  test('كبسة جديدة ما بتاخد كلام الكبسة اللي قبل', () async {
    final (ears, phone) = await ready();
    await ears.start();
    phone.hear('مين رسمك');
    await ears.finish(enough: (_) => true);
    await ears.start();
    phone.hear('كيفك');
    expect((await ears.finish(enough: (_) => true)).text, 'كيفك');
  });

  test('التجهيز مرة وحدة، حتى لو كبس وإحنا لسا عم نجهّز', () async {
    final phone = _Phone();
    SpeechToTextPlatform.instance = phone;
    final ears = Ears(SpeechToText.withMethodChannel());
    unawaited(ears.warmUp(locales));
    await wait(5);
    expect(await ears.init(locales), isTrue);
    expect(phone.inits, 1);
  });

  test('الموبايل ما بيرجّع قائمة اللغات أبداً (أندرويد 13): ما بنعلّق', () async {
    final (ears, _) = await ready((p) => p.localesHang = true);
    expect(ears.localeId, 'ar_JO');
  });

  test('الخدمة ما ردّت بالمرة لما فلّت: بنكمّل باللي انسمع', () async {
    final (ears, phone) = await ready((p) => p.stopHangs = true);
    await ears.start();
    phone.hear('كيفك');
    final clock = Stopwatch()..start();
    expect((await ears.finish(enough: (_) => true)).text, 'كيفك');
    expect(clock.elapsedMilliseconds, lessThan(1600));
  });
}
