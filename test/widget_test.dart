import 'package:flutter_test/flutter_test.dart';
import 'package:talking_walls/audio/envelope.dart';
import 'package:talking_walls/chat/claude.dart';

void main() {
  test('cleanForSpeech removes stage directions and symbols', () {
    expect(ClaudeClient.cleanForSpeech('*بيضحك* أهلين يا عمي! 😊'), 'أهلين يا عمي!');
    expect(ClaudeClient.cleanForSpeech('(بهدوء) **مرحبا**'), 'مرحبا');
  });

  test('simulated envelope stays between 0 and 1', () {
    final env = Envelope.simulated(const Duration(seconds: 3), seed: 7);
    for (var ms = 0; ms < 3000; ms += 37) {
      final v = env.at(Duration(milliseconds: ms));
      expect(v, inInclusiveRange(0.0, 1.0));
    }
  });
}
