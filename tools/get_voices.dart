// بينزّل أصوات الحيطان المجانية (حوالي 100 ميجا) لمجلد assets/voice/ قبل البناء:
//
//     dart run tools/get_voices.dart
//
// لازم مرة وحدة على كل كمبيوتر بتبني عليه (وعالماك كمان).
// ignore_for_file: avoid_print
import 'dart:io';

const base = 'https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models';
const voices = {
  'vits-piper-ar_JO-kareem-medium-int8': {
    'ar_JO-kareem-medium.onnx': 'kareem.onnx',
    'tokens.txt': 'kareem.tokens.txt',
  },
  'nabra-82m-arabic-int8': {
    'model.int8.onnx': 'nabra.onnx',
    'voices.bin': 'nabra.voices.bin',
    'tokens.txt': 'nabra.tokens.txt',
  },
};

Future<void> main() async {
  final out = Directory('assets/voice');
  if (!File('pubspec.yaml').existsSync() || !out.existsSync()) {
    print('شغّل الأمر من مجلد المشروع (اللي فيه pubspec.yaml).');
    exit(1);
  }
  for (final MapEntry(key: name, value: files) in voices.entries) {
    if (files.values.every((f) => File('${out.path}/$f').existsSync())) {
      print('$name: موجود');
      continue;
    }
    final tmp = Directory.systemTemp.createTempSync('walls_voice_');
    try {
      final archive = File('${tmp.path}/voice.tar.bz2');
      print('$name: عم ينزل...');
      final client = HttpClient();
      final res = await (await client.getUrl(Uri.parse('$base/$name.tar.bz2'))).close();
      if (res.statusCode != 200) throw HttpException('رد السيرفر ${res.statusCode}');
      await res.pipe(archive.openWrite());
      client.close();
      // tar موجود جاهز على ماك ولينكس وويندوز 10 وفوق
      final tar = Platform.isWindows ? '${Platform.environment['SystemRoot']}\\System32\\tar.exe' : 'tar';
      final r = await Process.run(tar, ['-xjf', 'voice.tar.bz2'], workingDirectory: tmp.path);
      if (r.exitCode != 0) throw ProcessException(tar, const ['-xjf'], '${r.stderr}', r.exitCode);
      for (final f in files.entries) {
        File('${tmp.path}/$name/${f.key}').copySync('${out.path}/${f.value}');
      }
      print('$name: تمام');
    } finally {
      tmp.deleteSync(recursive: true);
    }
  }
}
