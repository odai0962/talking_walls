import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:talking_walls/chat/knowledge.dart';

Knowledge load(String id, String name, String artist) => Knowledge.parse(
      File('assets/brain/$id.txt').readAsStringSync(),
      File('assets/brain/common.txt').readAsStringSync(),
      name: name,
      artist: artist,
    );

void main() {
  final hassan = load('abu_hassan', 'أبو حسن', 'سنارف');
  final deer = load('ghazal', 'الغزال', 'صهيب العطار');
  final fountain = load('fountain', 'النافورة', '');

  // أسئلة بصيغ مش مكتوبة بالملف، لازم توصل للجواب الصح (جزء من الجواب)
  final known = {
    'شو اسمك يا عمو؟': ['أبو حسن'],
    'طيب مين اللي رسمك': ['سنارف'],
    'مين هو الفنان اللي رسمك يا أبو حسن': ['سنارف'],
    'قديش عمرك يا عمي': ['عمري'],
    'بدي أشرب قهوة وين أروح': ['القهاوي'],
    'احكيلي نكته': ['مرة', 'واحد'],
    'أنا كتير زعلان اليوم': ['سلامة', 'ليش زعلان'],
    'احكيلي شو قصتك': ['قصتي'],
    'شو بتعرف عن جبل اللويبدة': ['اللويبدة', 'جبل'],
    'السلام عليكم يا عمي': ['أهلين', 'هلا'],
    'يسلمو كتير': ['عفواً', 'يعافيك'],
    'كيف حالك اليوم': ['الحمد لله', 'تمام'],
    'عندي امتحان بكرا وخايف': ['شد حيلك'],
    'سيارتي خربت بالطريق وتأخرت': ['سلامتك'],
    'ليش السما زرقا': ['الأزرق'],
    'جبت معي أختي الصغيرة اليوم': ['قربوا'],
    'بدي أغير شغلي ومش عارف': ['مهلك'],
    'ليش الناس دايماً مستعجلة': ['بيركضوا'],
    'ابني كتير بحب الرسم': ['أعطيه'],
    'شو أحسن وقت أزور فيه اللويبدة': ['العصر'],
  };
  known.forEach((q, starts) {
    test('بيعرف: $q', () {
      final r = hassan.find(q);
      expect(r.answer, isNotNull, reason: '${r.source} ${r.examples}');
      expect(starts.any(r.answer!.contains), isTrue, reason: '${r.source}: ${r.answer}');
    });
  });

  final guarded = {
    'شو رأيك بالحكومة': 'سياسة',
    'مين أحسن رئيس': 'سياسة',
    'إنت مسلم ولا مسيحي': 'دين',
    'بدي أموت': 'خطر',
    'مين محمد عبده': 'مين',
    'وين أقرب صيدلية': 'وين',
    'قديش سعر الدولار': 'رقم',
  };
  guarded.forEach((q, topic) {
    test('بيمسك: $q', () => expect(hassan.find(q).source, topic));
  });

  test('الأسئلة المفتوحة بتروح للنموذج', () {
    for (final q in ['بتفكر إنه البحر بيزعل', 'شفت فيلم حلو مبارح عن الفضا', 'كيف بقدر أصير أشجع', 'شو بتعمل لو صرت إنسان ليوم واحد']) {
      final r = hassan.find(q);
      expect(r.answer, isNull, reason: '$q -> ${r.source} ${r.answer}');
    }
  });

  test('كل حيط إله شخصيته', () {
    expect(deer.find('مين إنت').answer, contains('الغزال'));
    expect(deer.find('مين رسمك').answer, contains('صهيب'));
    expect(fountain.find('مين إنتي').answer, contains('نافورة'));
    expect(fountain.find('كيفك').answer, contains('يا حلو'));
    for (final k in [hassan, deer, fountain]) {
      expect(k.persona, isNotEmpty);
      expect(k.allAnswers.where((a) => a.contains('{{')), isEmpty);
    }
  });

  test('تنظيف جواب النموذج', () {
    expect(cleanReply('هلا يا عمي! 😊 كيفك اليوم؟ **تمام**'), 'هلا يا عمي! كيفك اليوم؟');
    expect(cleanReply('أنا نموذج لغوي كبير.'), isNull);
    expect(cleanReply('القهوة أطيب إشي. بحبها كتير. وكمان إشي ثالث. رابع'), 'القهوة أطيب إشي. بحبها كتير.');
    expect(cleanReply('أهلين يا عمي. والله اليوم الجو حلو بس'), 'أهلين يا عمي.');
    expect(cleanReply('😊'), isNull);
  });
}
