// بيجهّز كل الجمل الثابتة (القصص، كلام بنات النافورة، "ما سمعت إشي"...) كملفات صوت جوّا التطبيق،
// فأول ما الكاميرا تعرف الرسمة بتحكي فوراً، حتى على موبايل ضعيف. نفس الصوت اللي التطبيق بيعمله.
//
//     flutter test tools/make_lines.dart
//
// لازم بعد أي تعديل على النصوص أو الأصوات بـ walls.json، أو على القاموس (وزيد LocalVoice.speech).
// بده ملفات الأصوات: dart run tools/get_voices.dart
// ignore_for_file: avoid_print
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:talking_walls/audio/voice.dart';
import 'package:talking_walls/config/wall_config.dart';
import 'package:talking_walls/controller/walls_controller.dart';
import 'package:talking_walls/voice/engine.dart';

/// مجلد مكتبة الصوت لهاد الكمبيوتر.
String library() {
  final name = Platform.isWindows ? 'windows' : (Platform.isMacOS ? 'macos' : 'linux');
  final packages = jsonDecode(File('.dart_tool/package_config.json').readAsStringSync())['packages'] as List;
  final root =
      packages.cast<Map<String, dynamic>>().firstWhere((p) => p['name'] == 'sherpa_onnx_$name')['rootUri'] as String;
  final dir = Directory.fromUri(Uri.parse('$root/$name'));
  final arch = RegExp(r'"(?:.*_)?(x64|arm64)"').firstMatch(Platform.version)?.group(1) ?? 'x64';
  final inner = Directory('${dir.path}/${name == 'linux' && arch == 'arm64' ? 'aarch64' : arch}');
  return (inner.existsSync() ? inner : dir).path;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('الجمل الثابتة', () async {
    final config = await AppConfig.load();
    final out = Directory(Tts.linesDir)..createSync(recursive: true);
    final wanted = <String, (String, VoiceSpec)>{
      for (final wall in config.walls)
        for (final (line, voice) in fixedLines(wall))
          if (line.audio == null && voice.isLocal)
            '${Tts.lineKey(line.text!.trim(), voice)}.wav': (line.text!.trim(), voice),
    };
    for (final f in out.listSync().whereType<File>()) {
      if (f.path.endsWith('.wav') && !wanted.containsKey(f.uri.pathSegments.last)) f.deleteSync();
    }
    wanted.removeWhere((name, _) => File('${out.path}/$name').existsSync());
    print('${wanted.length} جملة جديدة');
    if (wanted.isEmpty) return;

    final work = Directory.systemTemp.createTempSync('walls_lines_');
    try {
      for (final f in Directory('assets/voice').listSync().whereType<File>()) {
        if (RegExp(r'(kareem|nabra)\.').hasMatch(f.path)) f.copySync('${work.path}/${f.uri.pathSegments.last}');
      }
      await VoiceEngine.teachG(work);
      // ويندوز عنده نسخة قديمة من onnxruntime لحاله، فبنفتح تبعتنا قبلها
      if (Platform.isWindows) DynamicLibrary.open('${library()}/onnxruntime.dll');
      final engine = VoiceEngine(
        work.path,
        File('assets/voice/tashkeel.bin').readAsBytesSync().buffer.asByteData(),
        library: library(),
      );
      for (final MapEntry(key: name, value: (text, voice)) in wanted.entries) {
        final sound = engine.say(
          text,
          engine: voice.engine,
          pitch: voice.enginePitch,
          rate: voice.engineRate,
          bedouin: voice.bedouin,
        );
        File('${out.path}/$name').writeAsBytesSync(sound);
        print('$name\t${voice.engine} ${voice.enginePitch}\t$text');
      }
    } finally {
      try {
        work.deleteSync(recursive: true);
      } catch (_) {} // ويندوز ماسك الملفات لحد ما يخلص البرنامج
    }
  }, timeout: const Timeout(Duration(minutes: 20)));
}
