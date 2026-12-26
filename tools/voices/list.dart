// كل جملة لازم تكون مسجّلة، وبصوت مين: بيكتبها بـ build/said.json، ومنها tools/voices/record.py بيسجّلهم.
//
//     flutter test tools/voices/list.dart
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:talking_walls/audio/voice.dart';
import 'package:talking_walls/config/wall_config.dart';
import 'package:talking_walls/controller/walls_controller.dart';

void main() {
  testWidgets('الجمل اللي بدها تسجيل', (tester) async {
    await tester.runAsync(() async {
      final config = await AppConfig.load(real: false); // التسجيلات الحقيقية مش عند الكل
      final out = {
        for (final wall in config.walls)
          for (final (text, voice) in saidLines(wall))
            Tts.saidKey(text, voice.said!): {'wall': wall.id, 'voice': voice.said, 'text': text},
      };
      File('build/said.json')
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(const JsonEncoder.withIndent(' ').convert(out));
      // ignore: avoid_print
      print('${out.length} جملة');
    });
  });
}
