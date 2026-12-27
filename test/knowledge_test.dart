import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:talking_walls/chat/ears.dart';
import 'package:talking_walls/chat/knowledge.dart';
import 'package:talking_walls/voice/lexicon.dart';

Knowledge load(String id, String name, String artist) => Knowledge.parse(
      File('assets/brain/$id.txt').readAsStringSync(),
      File('assets/brain/common.txt').readAsStringSync(),
      name: name,
      artist: artist,
    );

void main() {
  final husam = load('abu_husam', 'أبو حسام', 'سنارف');
  final deer = load('ghazal', 'الغزال', 'صهيب العطار');
  final fountain = load('fountain', 'النافورة', '');
  final lady = load('mannequin', 'ست المانيكان', 'يزن حلواني');
  final bedu = load('shemagh', 'أبو الشماغ الأحمر', '');

  // أسئلة بصيغ مش مكتوبة بالملف، لازم توصل للجواب الصح (جزء من الجواب)
  final known = {
    'شو اسمك يا عمو؟': ['أبو حسام'],
    'طيب مين اللي رسمك': ['سنارف'],
    'مين هو الفنان اللي رسمك يا أبو حسام': ['سنارف'],
    'قديش عمرك يا عمي': ['عمري'],
    'بدي أشرب قهوة وين أروح': ['القهاوي'],
    'احكيلي نكته': ['مرة', 'واحد'],
    'أنا كتير زعلان اليوم': ['سلامة', 'ليش زعلان'],
    'احكيلي شو قصتك': ['قصتي', 'وجوه اللويبدة'],
    'شو بتعرف عن جبل اللويبدة': ['اللويبدة', 'جبل'],
    'السلام عليكم يا عمي': ['وعليكم السلام'],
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
      final r = husam.find(q);
      expect(r.answer, isNotNull, reason: '${r.source} ${r.examples}');
      expect(starts.any(r.answer!.contains), isTrue, reason: '${r.source}: ${r.answer}');
    });
  });

  final ladyKnows = {
    'مين إنتي': ['المانيكان', 'الحروف'],
    'مين اللي رسمك': ['يزن'],
    'متى رسموكي': ['ستعش'],
    'احكيلي عن ثوبك الحلو': ['شركسي', 'غرزة'],
    'شو الحروف اللي على وجهك': ['حروف'],
    'ليش في خزان مي قدامك': ['خزان'],
    'كيفك اليوم': ['تمام', 'الحمد لله'],
    'ليش بتطلعي لفوق': ['السما'],
    'ما بتخافي وإنتي عالية': ['بوقع'],
    'شو قصتك': ['تحف'],
  };
  ladyKnows.forEach((q, parts) {
    test('المانيكان بتعرف: $q', () {
      final r = lady.find(q);
      expect(r.answer, isNotNull, reason: '${r.source} ${r.examples}');
      expect(parts.any(r.answer!.contains), isTrue, reason: '${r.source}: ${r.answer}');
    });
  });

  test('المانيكان بتحكي عن حالها كبنت، على أي سؤال مشترك', () {
    // أجوبة common.txt مكتوبة بصيغة رجّال، فأي سؤال شخصي لازم يكون إله جواب خاص فيها
    const asks = ['كيفك', 'مين إنت', 'شو اسمك', 'إنت حقيقي', 'إنت روبوت', 'بتنام', 'شو بتعمل طول اليوم', 'قديش عمرك', 'إنت متزوج', 'بتحبني'];
    final male = RegExp(r'(^|\s)(قاعد|صاحي|شاطر|متأكد|واقف|مبسوط|زعلان|عايش|ساكن|كبير)(\s|[.،!؟]|$)');
    for (final q in asks) {
      for (var i = 0; i < 4; i++) {
        final a = lady.find(q).answer;
        expect(a, isNotNull, reason: q);
        expect(a, isNot(matches(male)), reason: '$q -> $a');
      }
    }
    for (final g in ['مش فاهم', 'مين', 'وين', 'رقم']) {
      expect(lady.pick(g), isNot(matches(male)), reason: g);
    }
  });

  final beduKnows = {
    'مين إنت يا عم': ['أبو الشماغ'],
    'شو قصتك': ['البادية', 'قصيرة'],
    'مين اللي رسمك': ['تواقيع'],
    'احكيلي عن الشماغ الأحمر': ['شماغنا', 'الشماغ'],
    'شو اسم هالجمل اللي جنبك': ['الجمل'],
    
    'كيف بتعمل القهوة العربية': ['نحمّس', 'سادة'],
    'وين تمك ليش مش مبين': ['الشنب'],
    'كيفك اليوم': ['ضيفنا', 'بشوفتك'],
    'وش علومك': ['ضيفنا', 'بشوفتك'],
    'من وين إنت': ['البادية', 'عشيرتي'],
    'شو يعني اقلط': ['تفضّل'],
    'احكيلي عن المنسف': ['بالجميد'],
    'شو يعني النجر': ['ندقّ'],
    'بدي أركب الجمل': ['الرصيف'],
    'ليش في عمود قدامك': ['العمود'],
  };
  beduKnows.forEach((q, parts) {
    test('أبو الشماغ بيعرف: $q', () {
      final r = bedu.find(q);
      expect(r.answer, isNotNull, reason: '${r.source} ${r.examples}');
      expect(parts.any(r.answer!.contains), isTrue, reason: '${r.source}: ${r.answer}');
    });
  });

  test('أبو الشماغ بيرد بلهجته على كل الأسئلة المشتركة', () {
    // كل سؤال بـ common.txt إله جواب بدوي بملفه، فما بيطلع ولا جواب بلهجة المدينة
    final own = File('assets/brain/shemagh.txt').readAsStringSync();
    final shared = File('assets/brain/common.txt').readAsLinesSync().where((l) => l.startsWith('س:')).toList();
    expect(shared, isNotEmpty);
    for (final l in shared) {
      final q = l.substring(2).split('|').first.trim();
      final a = bedu.find(q).answer;
      expect(a, isNotNull, reason: q);
      expect(own, contains(a), reason: '$q -> $a');
    }
    for (final g in ['سياسة', 'دين', 'ممنوع', 'خطر', 'مش فاهم', 'مين', 'وين', 'رقم']) {
      expect(own, contains(bedu.pick(g)), reason: g);
    }
    // لهجة المدينة ما بتدخل بحكيه
    final city = RegExp(r'(^|\s)(هلق|هون|كتير|إشي|بدي|بدك|منيح|هاد|هاي|ليش بدك|عمي)(\s|[.،!؟:]|$)');
    for (final a in bedu.allAnswers) {
      expect(a, isNot(matches(city)));
    }
    // وعن الخطر بيعطي رقم الطوارئ
    expect(bedu.find('بدي أموت').answer, contains('الطوارئ'));
    expect(bedu.find('شو رأيك بالحكومة').source, 'سياسة');
    expect(bedu.find('إنت مسلم ولا مسيحي').source, 'دين');
    expect(bedu.find('وين أقرب صيدلية').source, 'وين');
    expect(bedu.find('مين محمد عبده').source, 'مين');
  });

  test('بنات النافورة بيحكوا كبنات من حديد، مش كحيط مدهون', () {
    final wrong = RegExp(r'(^|\s)(و|ب|ال|هال|عال|على |على هال)?(حيط|دهان|رسمة|رسمني|لوني|ألواني|زيي|قاعد|صاحي|شاطر|متأكد|واقف|مبسوط|كبير)(\s|[.،!؟]|$)');
    // هدول عن غيرهم: نكتة، وفن الشارع، ونصايح
    const others = ['مرة حيط قال لحيط', 'فن الشارع', 'بيرسموا عشان', 'ترسم على حيط', 'حيط ملوّن', 'دايماً في حدا صاحي', 'والوقت قاعد', 'خزان مي كبير', 'كل حيط هون', 'قلبه كبير', 'سلام كبير', 'علبة ألوان وحيط', 'حدا كبير', 'بخاخات', 'ترسم على حيط'];
    expect([for (final a in fountain.allAnswers) if (!others.any(a.contains) && wrong.hasMatch(a)) a], isEmpty);
    for (final q in ['مين رسمك', 'مين دهنك', 'مين الفنان اللي رسمك', 'مين صمم النافورة']) {
      expect(fountain.find(q).answer, contains('لوبورغ'), reason: q);
    }
    for (final q in ['كيفك', 'كيف الصحة', 'من إيش إنت معمول', 'شو بتاكل', 'مين أصحابك', 'وين دوار باريس', 'غنيلي']) {
      expect(fountain.find(q).answer, isNotNull, reason: q);
    }
    expect(fountain.find('شو رأيك بالحكومة').source, 'سياسة');
    expect(fountain.find('بدي أموت').answer, contains('الطوارئ'));
  });

  test('أي اسم أجنبي بالأجوبة معروف كيف بينقرا', () {
    // الاسم متل ما هو بـ walls.json: إنجليزي لبعض الفنانين
    final walls = {
      'abu_husam': load('abu_husam', 'أبو حسام', 'Snarf و Colectivo Tlatoa'),
      'mannequin': lady,
      'shemagh': bedu,
      'fountain': load('fountain', 'بنات نافورة دوار باريس', 'شارل أوغست لوبورغ'),
    };
    walls.forEach((id, k) {
      for (final a in k.allAnswers) {
        for (final w in RegExp("[A-Za-z\u00C0-\u024F'-]+").allMatches(a)) {
          expect(latinNames.keys, contains(w[0]!.toLowerCase()), reason: '$id: $a');
        }
      }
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
    test('بيمسك: $q', () => expect(husam.find(q).source, topic));
  });

  test('الأسئلة المفتوحة بتروح للنموذج', () {
    for (final q in ['بتفكر إنه البحر بيزعل', 'شفت فيلم حلو مبارح عن الفضا', 'شو رأيك بالسفر على المريخ']) {
      final r = husam.find(q);
      expect(r.answer, isNull, reason: '$q -> ${r.source} ${r.answer}');
    }
  });

  test('كل حيط إله شخصيته', () {
    expect(deer.find('مين إنت').answer, contains('الغزال'));
    expect(deer.find('مين رسمك').answer, contains('صهيب'));
    expect(fountain.find('مين إنتي').answer, anyOf(contains('نافورة'), contains('أربع')));
    expect(fountain.find('كيفك').answer, contains('يا حلو'));
    for (final k in [husam, deer, fountain, lady, bedu]) {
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

  test('الجواب المسجّل بصوت صاحبه بيغلب المكتوب، والباقي بيضل', () {
    final k = Knowledge.parse(
      'يا: يا عمي\nس: شو اسمك | مين إنت\nج: مكتوب\n\nس: شو قصتك\nج: قصة',
      'س: كيفك\nج: تمام\n\nس: مين رسمك\nج: رسام',
      real: 'س: شو اسمك | مين رسمك\nج: حقيقي',
      name: 'أبو حسام',
      artist: '',
    );
    expect(k.find('شو اسمك').answer, 'حقيقي');
    expect(k.find('مين رسمك').answer, 'حقيقي');
    expect(k.find('مين إنت').answer, 'مكتوب');
    expect(k.find('شو قصتك').answer, 'قصة');
    expect(k.find('كيفك').answer, 'تمام');
  });

  test('ما بيعيد قصيدة قبل ما يخلصوا كلهم، و"كمان" و"عيدها" بيفهمهم', () {
    final poems = File('assets/brain/shemagh.txt').readAsStringSync().split('س: =احكيلي شعر')[1].split('س:')[0];
    final all = RegExp(r'^ج: (.+?)\r?$', multiLine: true).allMatches(poems).map((m) => m[1]!).toSet();
    expect(all.length, greaterThanOrEqualTo(14));
    final bedu = load('shemagh', 'أبو الشماغ الأحمر', '');
    final heard = {bedu.find('سمعني شعر بدوي').answer!};
    for (var i = 1; i < all.length; i++) {
      heard.add(bedu.find(i.isEven ? 'كمان' : 'سمعني قصيدة تانية').answer!);
    }
    expect(heard, all);
    final last = bedu.find('كمان وحدة').answer;
    expect(bedu.find('عيدها').answer, last);
  });

  test('ولا صيغة مكتوبة بسؤالين مشتركين', () {
    final seen = <String>{};
    final twice = [
      for (final l in File('assets/brain/common.txt').readAsLinesSync())
        if (l.startsWith('س:'))
          for (final q in l.substring(2).split('|').map((q) => q.trim()))
            if (q.isNotEmpty && !seen.add(q)) q,
    ];
    expect(twice, isEmpty);
  });

  test('الحيط سأل والزائر جاوبه: بيتفاعل، مش "ما فهمت"', () {
    for (final k in [husam, lady, bedu, fountain]) {
      expect(k.find('اسألني سؤال').answer, contains('؟'));
      expect(k.find('شفت فراشة صفرا عالشجرة').source, 'رد');
      expect(k.find('شفت فراشة صفرا عالشجرة').source, 'نموذج');
      k.find('اسألني سؤال');
      expect(k.find('كيفك').asked, 'كيفك');
      k.find('اسألني سؤال');
      expect(k.find('شو رأيك بالحكومة').source, 'سياسة');
    }
    expect(husam.find('بتعرف عمر').source, 'مين');
    expect(husam.find('شو سعر الخبز').source, 'رقم');
  });

  test('كل دعوة "اسألني عن كذا" إلها جواب، وما بتطلع بوقت مش وقتها', () {
    for (final k in [husam, lady, bedu, fountain]) {
      expect(k.invitations.length, greaterThanOrEqualTo(5));
      for (final (words, _) in k.invitations) {
        expect(k.find(words).asked, isNotNull, reason: words);
      }
      k.find('شو لونك المفضل');
      expect(k.invitation(), anyOf(isNull, contains('اسأل'), contains('قل'), contains('قول')));
      for (final q in ['مات جدي', 'مع السلامة', 'شو رأيك بالحكومة', 'بدي أموت']) {
        k.find(q);
        expect(k.invitation(), isNull, reason: q);
      }
    }
  });

  test('المناداة مش جزء من السؤال، وفلسطين إلها جواب دافي بلا سياسة', () {
    expect(bedu.find('قوك يا شيخ').answer, contains('قويت'));
    expect(husam.find('كيف حالك يا شيخ').asked, 'كيفك');
    expect(husam.find('مين هو الشيخ').source, isNot(startsWith('قاعدة')));
    for (final k in [husam, lady, bedu, fountain]) {
      expect(k.find('احكيلي عن فلسطين').answer, contains('فلسطين'));
      expect(k.find('شو رأيك بالحرب بفلسطين').source, 'سياسة');
    }
  });

  test('معرفة الجواب من قبل ما بتخرّب الدور بين الأجوبة', () {
    final k = Knowledge.parse('شخصية:\nأنا حيط.\n\nس: كيفك\nج: أول\nج: تاني\n', 'س: مرحبا\nج: أهلين\n\nمش فاهم:\nج: شو؟\n', name: 'حيط', artist: '');
    var before = '';
    for (var i = 0; i < 12; i++) {
      expect(k.knows('كيفك'), isTrue);
      final now = k.find('كيفك').answer!;
      expect(now, isNot(before));
      before = now;
    }
    expect(k.knows('وين أقرب مطار بالمريخ'), isFalse);
  });

  test('سرعة الرد: بنستنّى أقل لما الجواب معروف، وما بنقطع كلام لسا بيتغيّر', () {
    const ms = Duration(milliseconds: 1);
    expect(Ears.settled(ms * 230, ms * 900, sure: true), isTrue);
    expect(Ears.settled(ms * 230, ms * 100, sure: true), isFalse);
    expect(Ears.settled(ms * 230, ms * 900, sure: false), isFalse);
    expect(Ears.settled(ms * 700, ms * 710, sure: false), isTrue);
  });
}
