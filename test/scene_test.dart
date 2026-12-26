import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:talking_walls/audio/pcm.dart';
import 'package:talking_walls/audio/scene.dart';

Pcm tone(double seconds, {int rate = 24000}) =>
    Pcm(Float32List.fromList([for (var i = 0; i < seconds * rate; i++) 0.5 * math.sin(i * 0.05)]), rate);

double loud(Pcm p, double from, double to) {
  var m = 0.0;
  for (var i = (from * p.rate).round(); i < (to * p.rate).round() && i < p.samples.length; i++) {
    m = math.max(m, p.samples[i].abs());
  }
  return m;
}

void main() {
  final parts = [
    ScenePart([2], Gesture.wave, [tone(5)]),
    ScenePart([3], Gesture.comb, [tone(4)]),
    ScenePart([0, 1, 2, 3], Gesture.push, [tone(3), tone(2.8), tone(3.1), tone(3)]),
  ];

  test('كل وحدة بتحكي بدورها، وإيدها بتلحق ترجع', () {
    final s = Scene.build(parts);
    expect(s.turns.map((t) => t.figure), [2, 3, 0, 1, 2, 3]);
    final a = s.turns[0], b = s.turns[1];
    // قبل ما تحكي في سكوت (بتفلت إيدها)، وما حدا بيقاطع حدا
    expect(loud(s.sound, 0, a.start + 0.7), 0);
    expect(loud(s.sound, a.start + 1, a.start + 2), greaterThan(0.4));
    expect(b.start, lessThan(a.end));
    expect(b.start + Scene.before, greaterThan(a.start + Scene.before + 5));
    expect(a.end - a.start, closeTo(Scene.before + 5 + Scene.after, 0.01));
    expect(s.sound.seconds, greaterThan(s.turns.last.end));
  });

  test('الأربعة مع بعض ما بيكسروا الصوت', () {
    final s = Scene.build(parts);
    expect(loud(s.sound, s.turns.last.start, s.turns.last.end), inInclusiveRange(0.3, 0.95));
  });

  test('التم بيتحرك عالكلام بس، مش على صوت الحديد', () {
    final s = Scene.build(parts, letGo: tone(0.3), hold: tone(0.3));
    expect(loud(s.sound, 0.5, 0.8), greaterThan(0.3));
    expect(s.envelope.at(const Duration(milliseconds: 650)), 0);
    expect(s.envelope.at(const Duration(milliseconds: 2500)), greaterThan(0.5));
  });

  test('جملة قصيرة: الإيد لسا إلها وقت تنزل وترجع', () {
    final s = Scene.build([ScenePart([1], Gesture.answer, [tone(0.4)])]);
    expect(s.turns.single.end - s.turns.single.start, greaterThanOrEqualTo(3.0));
  });

  test('الكاميرا بتعرف مين بيحكي بكل لحظة', () {
    final s = Scene.build(parts);
    expect(actsAt(s.turns, 2, 0.7), [2, 1, closeTo(2 - s.turns[0].start, 1e-9), s.turns[0].end - s.turns[0].start, 1, 0.7]);
    // وقت التسليم: الأولى بترجّع إيدها وساكتة، والتانية بلّشت
    final both = actsAt(s.turns, s.turns[1].start + 0.2, 0.5);
    expect(both.length, 12);
    expect(both[4], 0);
    expect(both[10], 1);
    expect(actsAt(s.turns, s.turns.last.end + 0.1, 1), isEmpty);
  });

  test('تغيير عدد العيّنات بيخلّي الطول زي ما هو', () {
    expect(tone(1, rate: 16000).at(24000).seconds, closeTo(1, 0.001));
  });
}
