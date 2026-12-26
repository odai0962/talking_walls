// تجربة الصوت والعقل على موبايل حقيقي أو محاكي بدون كاميرا:
//     flutter run -t tools/selftest.dart
// بيطبع النتائج بالـ log وبيشغّل الأصوات.
// ignore_for_file: avoid_print
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:talking_walls/audio/voice.dart';
import 'package:talking_walls/chat/local_brain.dart';
import 'package:talking_walls/config/wall_config.dart';
import 'package:talking_walls/controller/walls_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final text = ValueNotifier('...');
  runApp(MaterialApp(
    home: Scaffold(
      body: SafeArea(child: ValueListenableBuilder(valueListenable: text, builder: (_, v, _) => Text(v))),
    ),
  ));
  void say(String s) {
    print('SELFTEST $s');
    text.value += '\n$s';
  }

  try {
    final config = await AppConfig.load();
    say('walls ${config.walls.map((w) => '${w.id}:${w.canChat}').join(' ')} problems ${config.problems}');
    final c = WallsController(config);
    final sw = Stopwatch()..start();
    for (final w in config.walls) {
      sw.reset();
      // مثل التطبيق بالزبط: قصة النافورة مشهد من أصوات البنات الأربعة
      final clip = w.figures.isEmpty
          ? await c.lines.resolve(w.story!, w.voice, keep: false)
          : await c.lines.resolveScene(w.figures, w.together, 0);
      say('voice ${w.id} engine=${c.tts.lastVoice} problem=${c.tts.localProblem} '
          '${sw.elapsedMilliseconds}ms audio=${clip.envelope?.duration.inMilliseconds}ms '
          'bytes=${clip.filePath == null ? 0 : await File(clip.filePath!).length()} path=${clip.filePath ?? clip.assetPath}');
    }
    say(await c.testVoice());
    // سرعة الرد: من النص المسموع لأول صوت. أول مرة، وبعدين مرة تانية لنفس السؤال
    final player = VoicePlayer();
    for (final w in config.walls) {
      for (final q in ['مين رسمك', 'كيفك', 'شو اسمك', 'بتحب القهوة', 'مين رسمك', 'كيفك']) {
        sw.reset();
        final (a, fixed) = await c.think(w, q, const []);
        final clip = await c.lines.resolve(LineSpec(text: a, audio: w.real[a]), w.voice, keep: fixed);
        final ready = sw.elapsedMilliseconds;
        await player.load(clip);
        final loaded = sw.elapsedMilliseconds;
        await player.playFromStart();
        while (player.position == Duration.zero && sw.elapsedMilliseconds < 5000) {
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
        say('reply ${w.id} | $q | voice=${c.tts.lastVoice} ready=${ready}ms loaded=${loaded}ms sound=${sw.elapsedMilliseconds}ms');
        await Future<void>.delayed(const Duration(milliseconds: 700));
        await player.stop();
      }
    }
    sw.reset();
    await c.brain.prepare();
    say('brain ${c.brain.state.name} ${sw.elapsedMilliseconds}ms ${c.brain.error ?? ''}');
    if (c.brain.state == BrainState.missing && const bool.fromEnvironment('DOWNLOAD')) {
      await c.brain.download();
      say('download -> ${c.brain.state.name} ${sw.elapsedMilliseconds}ms ${c.brain.error ?? ''}');
    }
    for (final w in config.walls) {
      sw.reset();
      await c.brain.warmUp(w.knowledge!);
      say('warm ${w.id} ${sw.elapsedMilliseconds}ms');
      for (final q in ['مين رسمك؟', 'بتفكر إنه البحر بيزعل؟', 'سيارتي خربت بالطريق وتأخرت']) {
        sw.reset();
        final (a, fixed) = await c.think(w, q, const []);
        final t = sw.elapsedMilliseconds;
        await c.lines.resolve(LineSpec(text: a), w.voice, keep: fixed);
        say('${w.id} | $q | $a | think=${t}ms voice=${sw.elapsedMilliseconds - t}ms fixed=$fixed');
      }
    }
    say('DONE');
  } catch (e, st) {
    say('FAIL $e\n$st');
  }
}
