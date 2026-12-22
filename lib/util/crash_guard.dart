import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

class EngineBlocked implements Exception {
  const EngineBlocked();

  @override
  String toString() => 'وقّع التطبيق مرتين، فوقّفناه';
}

/// محرّك الصوت ومحرّك النموذج مكتبات C++: إذا موبايل ما ناسبها بتوقّع التطبيق كله،
/// و try/catch ما بتمسكها. فقبل أول تشغيل بنكتب علامة على الموبايل، وبنشيلها لما
/// يزبط. إذا لقينا العلامة ضايلة مرتين ورا بعض، بنفتح التطبيق بدون هالمحرّك.
class CrashGuard {
  static const _limit = 2;

  @visibleForTesting
  static Future<Directory> Function() directory = getApplicationSupportDirectory;

  /// كم مرة وقع قبل ما ينفتح التطبيق هالمرة.
  static final Map<String, int> _before = {};

  static Future<File> _file(String name) async => File('${(await directory()).path}/starting_$name');

  static Future<T> run<T>(String name, Future<T> Function() body) async {
    final file = await _file(name);
    final crashes = _before[name] ??= await file.exists() ? int.tryParse(await file.readAsString()) ?? 0 : 0;
    if (crashes >= _limit) throw const EngineBlocked();
    await file.writeAsString('${crashes + 1}', flush: true);
    final T result;
    try {
      result = await body();
    } finally {
      // وصلنا لهون = ما وقع، حتى لو طلع خطأ عادي
      if (await file.exists()) await file.delete();
    }
    _before[name] = 0;
    return result;
  }

  /// المستخدم طلب يجرّب كمان مرة.
  static Future<void> reset(String name) async {
    _before[name] = 0;
    final file = await _file(name);
    if (await file.exists()) await file.delete();
  }

  @visibleForTesting
  static void restart() => _before.clear();
}
