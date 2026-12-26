import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:talking_walls/util/crash_guard.dart';

void main() {
  test('محرّك بيوقّع التطبيق مرتين بيتوقف، وبيرجع لما المستخدم يطلب', () async {
    final dir = Directory.systemTemp.createTempSync('guard');
    addTearDown(() => dir.deleteSync(recursive: true));
    CrashGuard.directory = () async => dir;
    final mark = File('${dir.path}/start_x');

    // تشغيل عادي، وخطأ عادي: ما بيضل علامة
    expect(await CrashGuard.run('x', () async => 5), 5);
    await expectLater(CrashGuard.run('x', () async => throw const FormatException('خطأ')), throwsFormatException);
    expect(mark.existsSync(), isFalse);

    // وقوع = الشغلة ما بتخلص أبداً، والتطبيق بيفتح من جديد
    Future<void> crash() async {
      CrashGuard.restart();
      final started = Completer<void>();
      unawaited(CrashGuard.run('x', () {
        started.complete();
        return Completer<void>().future;
      }));
      await started.future;
    }

    await crash();
    await crash();
    expect(mark.readAsStringSync(), '2');
    CrashGuard.restart();
    var ran = false;
    await expectLater(CrashGuard.run('x', () async => ran = true), throwsA(isA<EngineBlocked>()));
    expect(ran, isFalse);

    await CrashGuard.reset('x');
    expect(await CrashGuard.run('x', () async => 7), 7);
    expect(mark.existsSync(), isFalse);

    // مرة وحدة بس (مثلاً المستخدم سكّر التطبيق) ما بتوقفه
    await crash();
    CrashGuard.restart();
    expect(await CrashGuard.run('x', () async => 9), 9);
  });

  test('إذا الشخص طلع من التطبيق وهو بيجهّز، ما بينحسب وقوع', () async {
    final dir = Directory.systemTemp.createTempSync('guard');
    addTearDown(() => dir.deleteSync(recursive: true));
    CrashGuard.directory = () async => dir;
    final mark = File('${dir.path}/start_x');
    Future<void> begin() async {
      CrashGuard.restart();
      final started = Completer<void>();
      unawaited(CrashGuard.run('x', () {
        started.complete();
        return Completer<void>().future;
      }));
      await started.future;
      expect(mark.existsSync(), isTrue);
    }

    for (var i = 0; i < 4; i++) {
      await begin();
      await CrashGuard.leave();
      expect(mark.existsSync(), isFalse);
    }
    // رجع عالتطبيق ووقع عن جد: بينحسب
    await begin();
    await CrashGuard.leave();
    await CrashGuard.comeBack();
    expect(mark.readAsStringSync(), '1');
    await begin();
    expect(mark.readAsStringSync(), '2');
    CrashGuard.restart();
    await expectLater(CrashGuard.run('x', () async => 1), throwsA(isA<EngineBlocked>()));
  });
}
