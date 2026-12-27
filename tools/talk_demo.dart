// التطبيق نفسه، بس كل كبسة "اضغط واحكي" بتسمع سؤال جاهز بدل المايك: لتجربة الأجوبة والدعوات على المحاكي.
//     flutter run -t tools/talk_demo.dart
// ignore_for_file: depend_on_referenced_packages
import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:speech_to_text_platform_interface/speech_to_text_platform_interface.dart';
import 'package:talking_walls/main.dart' as app;

const questions = [
  'شو قصتك', 'مين رسمك ومن متى موجود هون', 'احكيلي عنك', 'احكيلي قصة', 'كمان وحدة', 'كيف حالك', 'احكيلي عن الأردن', 'احكيلي عن الفن', 'احكيلي عن الرسم', //
  'اسألني سؤال', 'شفت فراشة صفرا',
];

class _Script extends SpeechToTextPlatform {
  int _next = 0;
  bool _open = false;

  @override
  Future<bool> hasPermission() async => true;
  @override
  Future<bool> initialize({debugLogging = false, List<SpeechConfigOption>? options}) async => true;
  @override
  Future<List<dynamic>> locales() async => ['ar_JO:Arabic'];

  @override
  Future<bool> listen({
    String? localeId,
    partialResults = true,
    onDevice = false,
    int listenMode = 0,
    sampleRate = 0,
    SpeechListenOptions? options,
  }) async {
    _open = true;
    onStatus?.call('listening');
    final words = questions[_next++ % questions.length];
    Timer(const Duration(milliseconds: 500), () {
      if (_open) {
        onTextRecognition?.call(jsonEncode({
          'resultType': 0,
          'finalResult': false,
          'alternates': [
            {'recognizedWords': words, 'confidence': 0.9},
          ],
        }));
      }
    });
    return true;
  }

  @override
  Future<void> stop() async {
    if (!_open) return;
    _open = false;
    onStatus?.call('notListening');
    onStatus?.call('done');
  }

  @override
  Future<void> cancel() => stop();
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SpeechToTextPlatform.instance = _Script();
  await app.main();
}
