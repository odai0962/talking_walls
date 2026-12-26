import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';

class EngineBlocked implements Exception {
  const EngineBlocked();

  @override
  String toString() => 'وقّع التطبيق مرتين، فوقّفناه';
}

/// محرّك الصوت ومحرّك النموذج مكتبات C++: إذا موبايل ما ناسبها بتوقّع التطبيق كله،
/// و try/catch ما بتمسكها. فقبل أول تشغيل بنكتب علامة على الموبايل، وبنشيلها لما
/// يزبط. إذا لقينا العلامة ضايلة مرتين ورا بعض، بنفتح التطبيق بدون هالمحرّك.
///
/// بس إذا الشخص طلع من التطبيق وهو بيجهّز (أو الموبايل سكّره بالخلفية)، هاد مش وقوع:
/// أول ما ينتقل للخلفية بنشيل العلامة، ولما يرجع بنرجّعها.
class CrashGuard {
  static const _limit = 2;

  @visibleForTesting
  static Future<Directory> Function() directory = getApplicationSupportDirectory;

  /// كم مرة وقع قبل ما ينفتح التطبيق هالمرة.
  static final Map<String, int> _before = {};

  /// اللي عم يجهزوا هلق.
  static final Set<String> _running = {};
  static AppLifecycleListener? _listener;

  /// مرة وحدة لما يفتح التطبيق.
  static void watch() => _listener ??= AppLifecycleListener(onHide: leave, onShow: comeBack);

  static Future<File> _file(String name) async => File('${(await directory()).path}/start_$name');

  static Future<void> _mark(String name, int crashes) async {
    final file = await _file(name);
    if (crashes > 0) {
      file.writeAsStringSync('$crashes', flush: true);
    } else if (file.existsSync()) {
      file.deleteSync();
    }
  }

  @visibleForTesting
  static Future<void> leave() async {
    for (final name in _running.toList()) {
      await _mark(name, _before[name] ?? 0);
    }
  }

  @visibleForTesting
  static Future<void> comeBack() async {
    for (final name in _running.toList()) {
      await _mark(name, (_before[name] ?? 0) + 1);
    }
  }

  static Future<T> run<T>(String name, Future<T> Function() body) async {
    final file = await _file(name);
    final crashes = _before[name] ??= await file.exists() ? int.tryParse(await file.readAsString()) ?? 0 : 0;
    if (crashes >= _limit) throw const EngineBlocked();
    await _mark(name, crashes + 1);
    _running.add(name);
    final T result;
    try {
      result = await body();
    } finally {
      // وصلنا لهون = ما وقع، حتى لو طلع خطأ عادي
      _running.remove(name);
      await _mark(name, 0);
    }
    _before[name] = 0;
    return result;
  }

  /// المستخدم طلب يجرّب كمان مرة.
  static Future<void> reset(String name) async {
    _before[name] = 0;
    await _mark(name, 0);
  }

  @visibleForTesting
  static void restart() {
    _before.clear();
    _running.clear();
  }
}
