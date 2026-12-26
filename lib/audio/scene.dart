import 'dart:math' as math;
import 'dart:typed_data';

import 'envelope.dart';
import 'pcm.dart';

/// شو بتعمل البنت وهي بتحكي (الأرقام زي native/statue/statue.h).
enum Gesture { still, wave, comb, give, warn, push, answer }

Gesture gestureNamed(String? name) =>
    Gesture.values.firstWhere((g) => g.name == name, orElse: () => Gesture.answer);

/// دور وحدة من البنات: مين، وشو بتعمل، ومن إيمتى لإيمتى (ثواني من أول الصوت).
class SceneTurn {
  const SceneTurn(this.figure, this.gesture, this.start, this.end);

  final int figure;
  final Gesture gesture;
  final double start, end;
}

/// كلام دور واحد قبل ما ينركّب.
class ScenePart {
  const ScenePart(this.figures, this.gesture, this.voices);

  final List<int> figures;
  final Gesture gesture;

  /// صوت لكل وحدة (بالدور لحالها: صوت واحد، ومع بعض: كلهم سوا).
  final List<Pcm> voices;
}

/// كذا وحدة بيحكوا ورا بعض: صوت واحد طويل، ومعه مين بيحكي بكل لحظة.
/// بيضل ملف واحد عشان يوقف ويكمّل من مكانه لما الكاميرا تضيّع النافورة (FR-005).
class Scene {
  Scene(this.sound, this.envelope, this.turns);

  final Pcm sound;

  /// علو الكلام بس، بلا صوت الحديد: التم بيتحرك عليه.
  final Envelope envelope;
  final List<SceneTurn> turns;

  /// قبل ما تحكي: بتطلّع على إيدها وبتفلت. وبعد ما تخلص: بترجّعها مكانها.
  static const before = 0.75, after = 1.35, overlap = 0.55;

  static Scene build(List<ScenePart> parts, {Pcm? letGo, Pcm? hold, int rate = 24000}) {
    final turns = <SceneTurn>[];
    final speech = <(double, Float32List, double)>[];
    final metal = <(double, Float32List)>[];
    var t = 0.15;
    for (final p in parts) {
      final voices = [for (final v in p.voices) v.at(rate)];
      final length = voices.fold(0.0, (m, v) => math.max(m, v.seconds));
      final hand = p.gesture != Gesture.push && p.gesture != Gesture.still;
      final lead = hand ? before : 0.35, tail = hand ? after : 0.5;
      // حركة الإيد بدها وقت: جملة قصيرة كتير ما بتقصّرها
      final end = t + math.max(lead + length + tail, hand ? 3.0 : 0.0);
      for (final f in p.figures) {
        turns.add(SceneTurn(f, p.gesture, t, end));
      }
      for (final v in voices) {
        speech.add((t + lead, v.samples, voices.length == 1 ? 1.0 : 1.35 / voices.length));
      }
      if (hand && letGo != null) metal.add((t + 0.38, letGo.at(rate).samples));
      if (hand && hold != null) metal.add((end - 0.18, hold.at(rate).samples));
      t = end - (hand ? overlap : 0);
    }
    final total = turns.fold(0.0, (m, x) => math.max(m, x.end)) + 0.3;
    final voice = Float32List((total * rate).ceil());
    void add(Float32List into, double at, Float32List x, double gain) {
      final o = (at * rate).round();
      for (var i = 0; i < x.length && o + i < into.length; i++) {
        into[o + i] += x[i] * gain;
      }
    }

    for (final (at, x, gain) in speech) {
      add(voice, at, x, gain);
    }
    final envelope = Envelope.of(Pcm(voice, rate));
    final all = Float32List.fromList(voice);
    for (final (at, x) in metal) {
      add(all, at, x, 1);
    }
    return Scene(Pcm(all, rate), envelope, turns);
  }
}

/// اللي بينبعت للكاميرا بهاي اللحظة: لكل وحدة شغّالة [مين، شو بتعمل، من قديش، طوله، بتحكي، فتحة التم].
List<double> actsAt(List<SceneTurn> turns, double now, double mouth) {
  final out = <double>[];
  for (final t in turns) {
    if (now < t.start || now >= t.end) continue;
    // بآخر الدور هي عم ترجّع إيدها، والصوت صار للي بعدها
    final talks = now < t.end - Scene.after + 0.25 || t.gesture == Gesture.push;
    out.addAll([
      t.figure.toDouble(),
      t.gesture.index.toDouble(),
      now - t.start,
      t.end - t.start,
      talks ? 1 : 0,
      talks ? mouth : 0,
    ]);
  }
  return out;
}
