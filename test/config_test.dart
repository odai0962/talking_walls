import 'package:flutter_test/flutter_test.dart';
import 'package:talking_walls/config/wall_config.dart';

void main() {
  testWidgets('walls.json loads: only approved walls, faces and persona ready', (tester) async {
    final config = await tester.runAsync(AppConfig.load);
    expect(config, isNotNull);
    final c = config!;
    for (final p in c.problems) {
      // ignore: avoid_print
      print('problem: $p');
    }
    expect(c.walls.map((w) => w.id), ['abu_husam', 'mannequin', 'fountain']);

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
    expect((lady.toNative()['parts']! as List).last, containsPair('bow', 0.016));
    expect(abu.relief!.lid, 0);
    expect(lady.voice.engine, 'nabra');
    expect(lady.lines['didntHear']!.text, isNot(contains('عمي')));
    // الغزال متخبّي بهاي النسخة، وملفاته موجودة
    expect(c.wall('ghazal'), isNull);
    expect(c.problems.where((p) => p.startsWith('ghazal')), isEmpty);
    expect(c.wall('fountain')!.manualTrigger, isTrue);
    expect(c.wall('fountain')!.images, isEmpty);
    expect(c.wall('erased_wall'), isNull);
    expect(c.settings.claudeModel, 'claude-opus-5-5');

    // الكل ببلاش وجوّا الموبايل: صوت محلي ونموذج محلي، وكل الحيطان بترد
    expect(c.settings.brain, 'local');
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
