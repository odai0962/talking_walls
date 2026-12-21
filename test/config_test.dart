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
    expect(abu.parts.map((p) => p.kind).toSet(), {'eye', 'mouth', 'hand'});
    for (final p in abu.parts) {
      expect(p.h, greaterThan(0));
      // ignore: avoid_print
      print('${p.kind} ${p.asset} x=${p.x} y=${p.y} w=${p.w} h=${p.h.toStringAsFixed(3)} flip=${p.flipX}');
    }
    expect(abu.lines.keys, containsAll(['greeting', 'offline', 'didntHear']));
    expect(c.wall('fountain')!.manualTrigger, isTrue);
    expect(c.settings.claudeModel, 'claude-opus-5-5');
  });
}
