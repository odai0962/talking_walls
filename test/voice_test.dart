import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:talking_walls/audio/envelope.dart';
import 'package:talking_walls/voice/jordanian.dart';
import 'package:talking_walls/voice/local_voice.dart';
import 'package:talking_walls/voice/tashkeel.dart';

void main() {
  final tashkeel = Tashkeel(ByteData.sublistView(File('assets/voice/tashkeel.bin').readAsBytesSync()));
  final phonemes = JordanianPhonemizer(tashkeel);
  String say(String t) => phonemes(t, PhonemeStyle.nabra).join('|');

  test('المُشكِّل بيطلع نفس النموذج الأصلي', () {
    // الجواب المرجعي من libtashkeel الأصلي (ONNX)
    expect(
      tashkeel('مرحبا! أنا الغزال اللي على حيط اللويبدة.').replaceAll('\u0651', ''),
      'مَرْحَبًا! أَنَا الْغَزَالُ اللِّيَّ عَلَى حَيْطِ اللُّوَيْبِدَة.'.replaceAll('\u0651', ''),
    );
  });

  test('لفظ أردني', () {
    expect(say('القهوة'), contains('ʔˈahwe')); // قاف = همزة، وتاء مربوطة = e
    expect(say('الشمس'), startsWith('iʃʃ')); // شمسية
    expect(say('بتعرف'), startsWith('btˈiʕrif'));
    expect(say('بيت'), contains('eː'));
    expect(say('الثقافة'), contains('q')); // قاف الفصحى بالكلمات الكبيرة
    expect(say('نافورة دوار باريس'), contains('naːfˈuːrit'));
    // كلمات نفس المفتاح بس لفظها غير
    expect(say('سلّم عليّ'), contains('ʕalˈajj'));
    expect(say('على الحيط'), startsWith('ʕˈala'));
    expect(say('صار إلي صوت'), contains('ʔˈili'));
    expect(say('هالحكي حلو'), contains('ħˈaki'));
    expect(say('أنا رسمة على حيط'), contains('rˈasme'));
    expect(say('اطلّع على ثوبي'), startsWith('ʔittˈallaʕ'));
    expect(say('وإنت كيفك؟'), contains('kˈiːfak'));
  });

  test('الأرقام والأسماء الأجنبية بتنحكى', () {
    expect(JordanianPhonemizer.numberWords(1985), 'ألف وتسعمية وخمسة وتمانين');
    expect(JordanianPhonemizer.normalize('عندي 3 قطط'), 'عندي تلاتة قطط');
    expect(JordanianPhonemizer.normalize('Snarf'), 'سنارف');
    expect(say('😊 !'), isEmpty);
  });

  test('كل الأصوات اللي بنطلّعها الصوتين بيعرفوها', () {
    final texts = [
      for (final f in Directory('assets/brain').listSync().whereType<File>())
        for (final l in f.readAsLinesSync())
          if (l.startsWith('ج:')) l.substring(2),
      'أبجد هوز حطي كلمن سعفص قرشت ثخذ ضظغ آه؟ مؤمن شيء، لؤلؤ؛ ڤيلا',
    ];
    for (final (file, style) in [('kareem', PhonemeStyle.kareem), ('nabra', PhonemeStyle.nabra)]) {
      final tokens = File('assets/voice/$file.tokens.txt');
      if (!tokens.existsSync()) {
        markTestSkipped('ملفات الأصوات مش نازلة: dart run tools/get_voices.dart');
        return;
      }
      final known = {for (final l in tokens.readAsLinesSync()) if (l.isNotEmpty) l.runes.first};
      for (final t in texts) {
        for (final s in phonemes(t, style)) {
          expect(s.runes.where((r) => !known.contains(r)).map(String.fromCharCode).toSet(), isEmpty, reason: '$file: $t');
        }
      }
    }
  });

  test('ملف WAV بينقرأ، والطبقة بتغيّر الطول', () {
    final x = Float32List.fromList([for (var i = 0; i < 22050; i++) 0.2 * math.sin(i * 0.06)]);
    expect(resample(x, 1.25).length, 17640);
    expect(resample(x, 1), same(x));
    final env = Envelope.fromWav(wav(x, 22050))!;
    expect(env.duration.inMilliseconds, closeTo(1000, 40));
    expect(env.at(const Duration(milliseconds: 500)), greaterThan(0.3));
  });
}
