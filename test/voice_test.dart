import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:talking_walls/audio/envelope.dart';
import 'package:talking_walls/audio/pcm.dart';
import 'package:talking_walls/audio/voice.dart';
import 'package:talking_walls/voice/engine.dart';
import 'package:talking_walls/voice/jordanian.dart';
import 'package:talking_walls/voice/studio.dart';
import 'package:talking_walls/voice/tashkeel.dart';

/// الجمل اللي فيها صوت مش معروف. التشكيل مرة وحدة لكل جملة، للصوتين.
Future<List<String>> _strangeSounds(List<String> texts, Map<PhonemeStyle, Set<int>> knownBy) => Isolate.run(() {
      final phonemes = JordanianPhonemizer(_OnceTashkeel(ByteData.sublistView(File('assets/voice/tashkeel.bin').readAsBytesSync())));
      return [
        for (final t in texts)
          for (final MapEntry(key: style, value: known) in knownBy.entries)
            for (final s in phonemes(t, style))
              if (s.runes.any((r) => !known.contains(r))) '${style == PhonemeStyle.kareem ? 'kareem' : 'nabra'}: $t ← ${s.runes.where((r) => !known.contains(r)).map(String.fromCharCode).toSet()}',
      ];
    });

class _OnceTashkeel extends Tashkeel {
  _OnceTashkeel(super.data);
  final _done = <String, String>{};
  @override
  String call(String text) => _done[text] ??= super.call(text);
}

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

  test('لفظ بدوي', () {
    String bedu(String t) => phonemes(t, PhonemeStyle.kareem, bedouin: true).join('|');
    String city(String t) => phonemes(t, PhonemeStyle.kareem).join('|');
    expect(bedu('القهوة'), contains('ɡˈahawa')); // قاف = گ، وتاء مربوطة = a
    expect(bedu('ضيفنا'), startsWith('ðˤ')); // ضاد = ظ
    expect(bedu('قلبي'), startsWith('ɡ'));
    expect(bedu('الثقافة'), contains('q')); // قاف الفصحى بتضل
    expect(bedu('شو يعني اقلط'), contains('ʔˈiɡlat̪'));
    // حيط ورا حيط: لهجة واحد ما بتعلق بالتاني
    expect(city('القهوة'), contains('ʔˈahwe'));
    expect(city('ضيف'), isNot(contains('ðˤ')));
    // "في" غير "فيّ"
    expect(city('شو في'), endsWith('fiː.'));
    expect(bedu('العدل فيّ'), endsWith('fijja.'));
  });

  test('الگاف البدوية بتنعمل من أصوات كريم نفسه', () async {
    final model = File('assets/voice/kareem.onnx');
    if (!model.existsSync()) {
      markTestSkipped('ملفات الأصوات مش نازلة: dart run tools/get_voices.dart');
      return;
    }
    final bytes = model.readAsBytesSync();
    expect(bytes.length, VoiceEngine.kareemSize);
    final table = Uint8List.sublistView(bytes, VoiceEngine.soundTable, VoiceEngine.soundTable + 256 * soundSize);
    final ids = {
      for (final l in File('assets/voice/kareem.tokens.txt').readAsLinesSync())
        if (l.lastIndexOf(' ') > 0) l.substring(0, l.lastIndexOf(' ')): int.parse(l.substring(l.lastIndexOf(' ') + 1)),
    };
    // نفس الأرقام اللي سمعناها وقسناها (المكان بالملف صح)
    final g = voicedK(table, ids)!;
    expect(g.take(8), [98, 142, 131, 107, 103, 88, 82, 121]);
    expect(g.fold(0, (a, b) => a + b), closeTo(19838, 20));
    // وإذا انكتبت مرة تانية بتضل زي ما هي
    final again = Uint8List.fromList(table)..setRange(ids['ɡ']! * soundSize, (ids['ɡ']! + 1) * soundSize, g);
    expect(voicedK(again, ids), g);
    expect(voicedK(table, {'k': 1}), isNull);

    // وبالملف نفسه: بيتغيّر سطر واحد بس
    final dir = Directory.systemTemp.createTempSync('walls_g_');
    try {
      final copy = model.copySync('${dir.path}/kareem.onnx');
      File('assets/voice/kareem.tokens.txt').copySync('${dir.path}/kareem.tokens.txt');
      await VoiceEngine.teachG(dir);
      final now = copy.readAsBytesSync();
      expect(now.length, bytes.length);
      final row = VoiceEngine.soundTable + ids['ɡ']! * soundSize;
      expect(now.sublist(row, row + soundSize), g);
      var changed = 0;
      for (var i = 0; i < now.length; i++) {
        if (now[i] != bytes[i] && (i < row || i >= row + soundSize)) changed++;
      }
      expect(changed, 0);
    } finally {
      dir.deleteSync(recursive: true);
    }
  });

  test('بيعرف إيمتى بيذكر الجمل', () {
    const text = 'يا هلا بالضيف. وهذا الجمل جاري.';
    const total = Duration(seconds: 6);
    final at = 6 * text.indexOf('الجمل') / text.length;
    Duration s(double x) => Duration(milliseconds: (x * 1000).round());
    expect(mentions(text, 'الجمل', total, s(at)), isTrue);
    expect(mentions(text, 'الجمل', total, s(at - 1)), isFalse);
    expect(mentions(text, 'الجمل', total, s(at + 2)), isFalse);
    expect(mentions('', 'الجمل', total, s(1)), isFalse);
  });

  test('الأرقام والأسماء الأجنبية بتنحكى', () {
    expect(JordanianPhonemizer.numberWords(1985), 'ألف وتسعمية وخمسة وتمانين');
    expect(JordanianPhonemizer.normalize('عندي 3 قطط'), 'عندي تلاتة قطط');
    expect(JordanianPhonemizer.normalize('Snarf'), 'سنارف');
    expect(say('😊 !'), isEmpty);
  });

  test('كل الأصوات اللي بنطلّعها الصوتين بيعرفوها', () async {
    final texts = {
      for (final f in Directory('assets/brain').listSync().whereType<File>())
        for (final l in f.readAsLinesSync())
          if (l.startsWith('ج:')) l.substring(2),
      'أبجد هوز حطي كلمن سعفص قرشت ثخذ ضظغ آه؟ مؤمن شيء، لؤلؤ؛ ڤيلا',
    }.toList();
    final knownBy = <PhonemeStyle, Set<int>>{};
    for (final (file, style) in [('kareem', PhonemeStyle.kareem), ('nabra', PhonemeStyle.nabra)]) {
      final tokens = File('assets/voice/$file.tokens.txt');
      if (!tokens.existsSync()) {
        markTestSkipped('ملفات الأصوات مش نازلة: dart run tools/get_voices.dart');
        return;
      }
      knownBy[style] = {for (final l in tokens.readAsLinesSync()) if (l.isNotEmpty) l.runes.first};
    }
    // آلاف الجمل، والمُشكِّل بطيء: بنقسمهم على كم معالج
    const parts = 6;
    final strange = await Future.wait([for (var i = 0; i < parts; i++) _strangeSounds([for (var k = i; k < texts.length; k += parts) texts[k]], knownBy)]);
    expect(strange.expand((s) => s), isEmpty);
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('ملف WAV بينقرأ، والطبقة بتغيّر الطول', () {
    final x = Float32List.fromList([for (var i = 0; i < 22050; i++) 0.2 * math.sin(i * 0.06)]);
    expect(resample(x, 1.25).length, 17640);
    expect(resample(x, 1), same(x));
    final env = Envelope.fromWav(wav(x, 22050))!;
    expect(env.duration.inMilliseconds, closeTo(1000, 40));
    expect(env.at(const Duration(milliseconds: 500)), greaterThan(0.3));
  });

  test('ملف مضغوط (IMA ADPCM) بينفك زي ما طلع من أداة التسجيل', () {
    // ستين عيّنة من tools/voices/adpcm.py، وكيف لازم يرجعوا
    final file = Uint8List.fromList([
      82, 73, 70, 70, 88, 0, 0, 0, 87, 65, 86, 69, 102, 109, 116, 32, 20, 0, 0, 0, 17, 0, 1, 0, 192, 93, 0, 0, 236, 51, 0, 0, //
      36, 0, 4, 0, 2, 0, 65, 0, 102, 97, 99, 116, 4, 0, 0, 0, 60, 0, 0, 0, 100, 97, 116, 97, 36, 0, 0, 0, 0, 0, 33, 0, //
      32, 86, 36, 208, 207, 189, 155, 64, 85, 52, 35, 144, 205, 188, 187, 9, 66, 53, 35, 2, 169, 203, 187, 137, 40, 33, 18, 0, //
      136, 136, 128, 128,
    ]);
    final pcm = Pcm.fromWav(file)!;
    expect((pcm.samples.length, pcm.rate), (60, 24000));
    expect([for (var i = 0; i < 60; i += 7) (pcm.samples[i] * 32768).round()], [0, 1444, -7423, 11652, -5723, -4263, 8443, -4476, 387]);
  });

  test('كل الأصوات بنفس العلو، وما في إشي بيتكسّر', () {
    Float32List tone(double loud) => Float32List.fromList([
          for (var i = 0; i < 48000; i++) loud * math.sin(i * 0.06) * (0.4 + 0.6 * math.sin(i * 0.0005).abs()),
        ]);
    for (final loud in [0.05, 0.3, 0.95]) {
      final y = finish(tone(loud), 24000);
      expect(loudness(y, 24000), closeTo(target, 1), reason: '$loud');
      expect(y.fold(0.0, (m, v) => math.max(m, v.abs())), lessThanOrEqualTo(ceiling + 1e-6));
      expect(y.first, 0);
      expect(y.last.abs(), lessThan(0.001));
    }
    // قمة وحدة عالية: بتنمسك، والباقي بيضل زي ما هو
    final x = tone(0.3)..[20000] = 3;
    final far = x[5000];
    limit(x, 24000);
    expect(x[20000], lessThanOrEqualTo(ceiling + 1e-6));
    expect(x[5000], far);
    expect(finish(Float32List(24000), 24000).every((v) => v == 0), isTrue);
  });
}
