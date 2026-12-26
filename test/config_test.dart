import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:talking_walls/audio/voice.dart';
import 'package:talking_walls/config/wall_config.dart';
import 'package:talking_walls/controller/walls_controller.dart';

void main() {
  testWidgets('كل جملة مكتوبة إلها تسجيل جوّا التطبيق، وبلا ملفات زيادة', (tester) async {
    // بلا التسجيلات الحقيقية: مش موجودة عند اللي بينزّل الكود من GitHub
    final config = (await tester.runAsync(() => AppConfig.load(real: false)))!;
    final wanted = <String, String>{};
    for (final wall in config.walls) {
      final voices = [wall.voice, for (final f in wall.figures) f.voice];
      expect(voices.every((v) => v.said != null), isTrue, reason: wall.id);
      for (final (text, voice) in saidLines(wall)) {
        wanted[Tts.saidAsset(text, voice.said!)] = '${voice.said}: $text';
      }
    }
    final files = {
      for (final dir in [Tts.saidDir, realDir])
        for (final f in Directory(dir).listSync().whereType<File>())
          if (f.path.endsWith('.wav')) '$dir${f.uri.pathSegments.last}',
    };
    // صوت أبو حسام خاص: مش موجود عند اللي بينزّل الكود من GitHub
    if (!files.any((f) => f.startsWith(realDir))) wanted.removeWhere((k, _) => k.startsWith(realDir));
    const how = 'سجّل الناقص: README ← "كيف بنسجّل الأصوات"';
    expect({for (final w in wanted.entries) if (!files.contains(w.key)) w.value}, isEmpty, reason: how);
    // القصة، وكلام البنات بأصواتهم الأربعة
    expect(fixedLines(config.wall('mannequin')!).length, 6);
    expect(fixedLines(config.wall('fountain')!).length, 28);
    // كل بنت إلها صوتها
    expect({for (final f in config.wall('fountain')!.figures) f.voice.said}, hasLength(4));
  });

  testWidgets('walls.json loads: only approved walls, faces and persona ready', (tester) async {
    final config = await tester.runAsync(AppConfig.load);
    expect(config, isNotNull);
    final c = config!;
    for (final p in c.problems) {
      // ignore: avoid_print
      print('problem: $p');
    }
    expect(c.walls.map((w) => w.id), ['abu_husam', 'mannequin', 'shemagh', 'fountain']);

    final abu = c.wall('abu_husam')!;
    expect(abu.type, WallType.chat);
    expect(abu.persona, contains('أبو حسام'));
    expect(abu.persona, isNot(contains('{{')));
    // الرسمة نفسها بتتحرك: عينين وتم من نوع warp، بدون صور ملزوقة
    expect(abu.parts.map((p) => p.kind).toList(), ['eye', 'eye', 'mouth']);
    expect(abu.artist, isNotEmpty);
    for (final p in abu.parts) {
      expect(p.isWarp, isTrue);
      expect(p.asset, isEmpty);
      expect(p.h, greaterThan(0));
      // ignore: avoid_print
      print('${p.kind} ${p.asset} x=${p.x} y=${p.y} w=${p.w} h=${p.h.toStringAsFixed(3)} flip=${p.flipX}');
    }
    // بيطلع 3D من الحيط
    expect(abu.images.single.asset, 'assets/walls/abu_husam.jpg');
    expect(abu.relief!.asset, 'assets/walls/abu_husam.relief');
    expect(abu.relief!.depth, inInclusiveRange(0.05, 0.25));
    expect(abu.toNative()['relief'], containsPair('asset', 'assets/walls/abu_husam.relief'));
    expect(abu.parts.last.tilt, isNot(0));
    expect(abu.lines.keys, containsAll(['greeting', 'offline', 'didntHear']));
    // ست المانيكان: على بناية، عيونها وتمها مايلين، والحروف بتلمع حوالين تمها
    final lady = c.wall('mannequin')!;
    expect(lady.type, WallType.story);
    expect(lady.artist, 'يزن حلواني');
    expect(lady.story!.text, contains('المانيكان'));
    expect(lady.parts.map((p) => p.kind).toList(), ['eye', 'eye', 'mouth']);
    expect(lady.parts.last.bow, greaterThan(0));
    expect(lady.toNative()['relief'], allOf(containsPair('glint', 0.22), containsPair('lid', 2.4)));
    expect((lady.toNative()['parts']! as List).last, containsPair('bow', lady.parts.last.bow));
    expect(abu.relief!.lid, 0);
    expect(lady.voice.engine, 'nabra');
    expect(lady.lines['didntHear']!.text, isNot(contains('عمي')));
    // أبو الشماغ: تمّه تحت الشنب، عيونه بتتحرك، شماغه بيتموّج، وبيحكي بدوي
    final bedu = c.wall('shemagh')!;
    expect(bedu.type, WallType.story);
    expect(bedu.artist, isEmpty); // ما بنعرف مين الفنان بالزبط، فما بنكتب اسم
    expect(bedu.story!.text, allOf(contains('الشماغ'), contains('الجمل')));
    expect(bedu.parts.map((p) => p.kind).toList(), ['eye', 'eye', 'mouth']);
    expect(bedu.parts.last.covered, isTrue);
    expect(bedu.parts.take(2).every((p) => p.iris.length == 4 && p.iris[2] > 0), isTrue);
    expect(bedu.relief!.wind, greaterThan(0));
    expect(bedu.story!.text, contains(bedu.relief!.glanceWord));
    // العمود اللي قدّامه: عينه وشنبه بيوقفوا وهو مارق
    expect(bedu.relief!.post, [0.218, 0.356, 0.024]);
    expect((bedu.toNative()['relief']! as Map)['post'], bedu.relief!.post);
    expect(abu.relief!.post, isEmpty);
    expect(abu.toNative()['relief']! as Map, isNot(contains('post')));
    expect(bedu.voice.engine, 'kareem');
    expect(bedu.voice.bedouin, isTrue);
    expect(bedu.voice.localKey, isNot(abu.voice.localKey));
    expect(abu.voice.bedouin, isFalse);
    expect(lady.parts.last.covered, isFalse);
    // الغزال متخبّي بهاي النسخة، وملفاته موجودة
    expect(c.wall('ghazal'), isNull);
    expect(c.problems.where((p) => p.startsWith('ghazal')), isEmpty);
    expect(c.wall('fountain')!.manualTrigger, isTrue);
    expect(c.wall('fountain')!.images, isEmpty);
    expect(c.wall('erased_wall'), isNull);
    expect(c.settings.claudeModel, 'claude-opus-5-5');

    // الكل ببلاش وجوّا الموبايل: كل الحكي مسجّل من قبل، وكل الحيطان بترد
    expect(c.settings.brain, 'written');
    expect(c.settings.freeTalk, isFalse);
    expect(c.settings.localBrain.sha256, hasLength(64));
    for (final w in c.walls) {
      expect(w.canChat, isTrue, reason: w.id);
      expect(w.voice.isLocal, isTrue, reason: w.id);
    }
    expect(abu.voice.engine, 'kareem');
    expect(abu.voice.enginePitch, lessThan(1));
    expect(c.wall('fountain')!.voice.engine, 'nabra');
    expect(abu.knowledge!.find('مين رسمك').answer, contains('Snarf'));
  });
}
