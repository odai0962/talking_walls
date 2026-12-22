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
    expect(c.walls.map((w) => w.id), ['ghazal', 'abu_hassan', 'fountain']);

    final abu = c.wall('abu_hassan')!;
    expect(abu.type, WallType.chat);
    expect(abu.persona, contains('أبو حسن'));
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
    expect(abu.lines.keys, containsAll(['greeting', 'offline', 'didntHear']));
    final ghazal = c.wall('ghazal')!;
    expect(ghazal.parts.every((p) => p.isWarp), isTrue);
    expect(ghazal.images.single.asset, 'assets/walls/real_ghazal.jpg');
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
