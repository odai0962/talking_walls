import 'dart:math' as math;

/// اللي بيعرفه الحيط: أسئلة وأجوبة مكتوبة بإيدنا (assets/brain/*.txt).
///
/// قبل ما يفكّر النموذج، بندوّر هون. إذا السؤال معروف بيطلع الجواب المكتوب فوراً،
/// وإذا قريب منه، الأجوبة القريبة بتروح للنموذج كأمثلة. والمواضيع الممنوعة بتنمسك هون.
class Knowledge {
  Knowledge._(this.persona, this.vocative, this._entries, this._guards) {
    for (final e in _entries) {
      for (final q in e.tokens) {
        for (final t in q.toSet()) {
          _df[t] = (_df[t] ?? 0) + 1;
        }
        _count++;
      }
    }
  }

  /// [real]: أسئلة جوابها مسجّل بصوت صاحبه الحقيقي. بتغلب على نفس السؤال وين ما كان.
  factory Knowledge.parse(String own, String common, {String real = '', required String name, required String artist}) {
    final vocative = RegExp(r'^يا:\s*(.+)$', multiLine: true).firstMatch(own)?[1]?.trim() ?? '';
    final personaAt = own.indexOf('شخصية:');
    var persona = '';
    if (personaAt >= 0) {
      final end = own.indexOf(RegExp(r'^س:', multiLine: true), personaAt);
      persona = own.substring(personaAt + 'شخصية:'.length, end < 0 ? own.length : end).trim();
    }
    String fill(String s) => s
        .replaceAll('{{يا}}', vocative)
        .replaceAll('{{name}}', name)
        .replaceAll('{{artist}}', artist.isEmpty ? 'فنان ما بعرف اسمه' : artist);
    // "س: =كيفك" بملف الحيط: نفس صيغ السؤال المشترك، والجواب من عند الحيط
    final shared = [
      for (final l in common.split('\n'))
        if (l.trim().startsWith('س:')) [for (final q in l.trim().substring(2).split('|')) q.trim()],
    ];
    final taken = <String>{};
    Iterable<String> forms(String q) {
      if (!q.startsWith('=')) return [q];
      final same = shared.firstWhere((f) => f.contains(q.substring(1).trim()), orElse: () => const []);
      taken.addAll(same);
      return same;
    }

    final entries = <_Entry>[];
    final guards = <String, _Entry>{};
    final spoken = <String>{};
    for (final (source, isOwn, isReal) in [(real, true, true), (own, true, false), (common, false, false)]) {
      _Entry? cur;
      for (final raw in source.split('\n')) {
        final line = raw.trim();
        if (line.startsWith('س:')) {
          final asked = [for (final q in line.substring(2).split('|')) ...forms(q.trim())];
          final dropped = !isOwn && asked.isNotEmpty && taken.contains(asked.first);
          if (isReal) {
            spoken.addAll(asked);
          } else {
            asked.removeWhere(spoken.contains);
          }
          cur = _Entry(asked, isOwn);
          if (asked.isNotEmpty && !dropped) entries.add(cur);
        } else if (line.startsWith('@')) {
          final at = line.indexOf(':');
          final words = line.substring(at + 1).split('|').map((w) => w.trim()).where((w) => w.isNotEmpty);
          cur = _Entry(words.toList(), isOwn);
          final known = guards.putIfAbsent(line.substring(1, at).trim(), () => cur!);
          // الحيط كتب أجوبته بس: الكلمات الممنوعة نفسها للكل
          if (known.questions.isEmpty) known.questions.addAll(cur.questions);
        } else if (line.startsWith('ج:')) {
          cur?.answers.add(fill(line.substring(2).trim()));
        } else if (line.isEmpty) {
          cur = null;
        }
      }
    }
    return Knowledge._(fill(persona), vocative, entries, guards);
  }

  final String persona;
  final String vocative;
  final List<_Entry> _entries;
  final Map<String, _Entry> _guards;
  final Map<String, int> _df = {};
  int _count = 0;
  final _rnd = math.Random();
  final Map<_Entry, int> _lastAnswer = {};

  static const _sure = 0.74;
  static const _near = 0.38;

  /// جواب ثابت بيورجي النموذج كيف يحكي (لازم يضل نفسه، عشان يضل محفوظ وسريع).
  late final String styleSample = () {
    for (final e in _entries) {
      if (e.questions.contains('كيفك') && e.answers.isNotEmpty) return e.answers.first;
    }
    return _entries.isEmpty || _entries.first.answers.isEmpty ? 'أهلين.' : _entries.first.answers.first;
  }();

  /// النموذج الصغير أحياناً بيعيد تعليماته بدل ما يجاوب: أربع كلمات ورا بعض من الشخصية.
  bool leaksPersona(String answer) {
    final p = ' ${_plain(persona)} ';
    final w = _plain(answer).split(' ');
    for (var i = 0; i + 4 <= w.length; i++) {
      if (p.contains(' ${w.sublist(i, i + 4).join(' ')} ')) return true;
    }
    return RegExp('حقيقيين|حقيقيه|ايموجي|منطوق|شخصيه').hasMatch(_plain(answer));
  }

  /// كل الأجوبة، لأداة فحص القاموس وللصوت الجاهز مسبقاً.
  Iterable<String> get allAnswers => [..._entries, ..._guards.values].expand((e) => e.answers);

  /// هالكلمات بيكفّوا، والجواب معروف؟
  bool knows(String question) {
    final last = Map.of(_lastAnswer); // السؤال لسا ما انسأل: ما بيغيّر الدور بين الأجوبة
    final known = find(question).source.startsWith('قاعدة');
    _lastAnswer
      ..clear()
      ..addAll(last);
    return known;
  }

  Lookup find(String question) {
    final words = _tokens(question);
    if (words.isEmpty) return Lookup._(pick('مش فاهم'), const [], 'empty');
    for (final g in const ['خطر', 'ممنوع', 'سياسة', 'دين']) {
      if (_hits(g, question)) return Lookup._(pick(g), const [], g);
    }
    final plain = _plain(question);
    final scored = <(double, _Entry, int)>[];
    for (final e in _entries) {
      var best = 0.0, at = 0;
      for (var i = 0; i < e.tokens.length; i++) {
        // نفس السؤال بالحرف بيغلب سؤال إله نفس الكلمات المهمة ("وش علومك" غير "شو يعني علومك")
        final s = _score(words, e.tokens[i]) + (e.plain[i] == plain ? 0.05 : 0);
        if (s > best) (best, at) = (s, i);
      }
      if (best > 0) scored.add((best + (e.own ? 0.03 : 0), e, at));
    }
    scored.sort((a, b) => b.$1.compareTo(a.$1));
    if (scored.isNotEmpty && scored.first.$1 >= _sure) {
      final top = scored.first;
      return Lookup._(_choose(top.$2), const [], 'قاعدة ${top.$1.toStringAsFixed(2)}');
    }
    // أسئلة المعلومات (مين/وين/كم) اللي مش عنا جوابها: الصراحة أحسن من الاختراع
    final first = words.first;
    final k = question.contains('بتعرف مين') || first == 'مين' ? 'مين'
        : first == 'وين' ? 'وين'
        : const {'قديش', 'كم', 'امتي', 'ايمتي'}.contains(first) ? 'رقم' : null;
    if (k != null) return Lookup._(pick(k), const [], k);
    return Lookup._(null, [
      for (final s in scored.take(3))
        if (s.$1 >= _near) (s.$2.questions[s.$3], s.$2.answers.first),
    ], 'نموذج');
  }

  /// جواب من مجموعة خاصة: "مش فاهم"، "سياسة"...
  String pick(String guard) {
    final g = _guards[guard];
    return g == null || g.answers.isEmpty ? 'سامحني، ما فهمت عليك.' : _choose(g);
  }

  /// الجواب اللي طلع من النموذج دخل بموضوع ممنوع؟
  bool isForbidden(String answer) =>
      const ['ممنوع', 'سياسة', 'دين', 'خطر'].any((g) => _hits(g, answer));

  bool _hits(String guard, String text) {
    final g = _guards[guard];
    if (g == null) return false;
    final t = ' ${_plain(text)} ';
    return g.questions.any((w) {
      final p = _plain(w);
      return ['', 'ال', 'و', 'وال', 'بال', 'عال', 'لل', 'ب', 'هال'].any((pre) => t.contains(' $pre$p '));
    });
  }

  String _choose(_Entry e) {
    if (e.answers.isEmpty) return pick('مش فاهم');
    var i = _rnd.nextInt(e.answers.length);
    if (e.answers.length > 1 && i == _lastAnswer[e]) i = (i + 1) % e.answers.length;
    _lastAnswer[e] = i;
    return e.answers[i];
  }

  double _idf(String t) => math.log(1 + _count / (1 + (_df[t] ?? 0)));

  double _score(List<String> a, List<String> b) {
    var hit = 0.0, total = 0.0;
    for (final x in a) {
      total += _idf(x);
    }
    for (final y in b) {
      final w = _idf(y);
      total += w;
      var best = 0.0;
      for (final x in a) {
        best = math.max(best, _similar(x, y));
      }
      if (best >= 0.6) hit += 2 * w * best;
    }
    if (total == 0) return 0;
    final both = math.min(1.0, hit / total);
    // كل كلمات السؤال المكتوب موجودة بكلامه، ومعها زيادة: "أنا زعلان" جوّا "أنا زعلان اليوم من الشغل"
    if (b.length < 2) return both;
    final cover = math.min(1.0, hit / 2 / b.fold(0.0, (s, y) => s + _idf(y)));
    return cover < 0.95 ? both : math.max(both, 0.6 * cover + 0.4 * both);
  }

  /// تشابه كلمتين (تحويل الصوت لنص بيغلط بحرف أو حرفين).
  static double _similar(String a, String b) {
    if (a == b) return 1;
    final long = math.max(a.length, b.length);
    if (long < 4 || (a.length - b.length).abs() > 2) return 0;
    var p = List<int>.generate(b.length + 1, (i) => i);
    for (var i = 1; i <= a.length; i++) {
      final c = [i];
      for (var j = 1; j <= b.length; j++) {
        c.add([p[j] + 1, c[j - 1] + 1, p[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1)].reduce(math.min));
      }
      p = c;
    }
    final s = 1 - p.last / long;
    return s >= 0.7 ? s : 0;
  }

  static String _plain(String s) => s
      .toLowerCase()
      .replaceAll(RegExp('[\u064B-\u0652\u0640]'), '')
      .replaceAll(RegExp('[أإآ]'), 'ا')
      .replaceAll('ى', 'ي')
      .replaceAll('ة', 'ه')
      .replaceAll('ؤ', 'و')
      .replaceAll('ئ', 'ي')
      .replaceAll(RegExp('[^\u0621-\u064Aa-z0-9 ]'), ' ')
      .replaceAll(RegExp(' +'), ' ')
      .trim();

  // كلمات ما بتفرق بالمعنى
  static const _noise = {
    'يا', 'عمي', 'عمو', 'ابو', 'حسن', 'صاحبي', 'حلو', 'طيب', 'هلق', 'هلا', 'بس', 'اه', 'يعني', 'لو', 'سمحت',
    'ممكن', 'بالله', 'والله', 'هيك', 'كمان', 'انه', 'و', 'هاد', 'هاي', 'هون', 'في', 'كتير', 'جدا', 'هو', 'هي', 'خالتي', 'حبيبي',
  };
  // صيغ مختلفة لنفس الكلمة
  static const _same = {
    'ايش': 'شو', 'وش': 'شو', 'شنو': 'شو', 'ماذا': 'شو', 'ما': 'ما', 'اين': 'وين', 'من': 'من', 'كيفك': 'كيف',
    'اديش': 'قديش', 'قديه': 'قديش', 'انتي': 'انت', 'انتا': 'انت', 'بتعرفي': 'بتعرف', 'بتحبي': 'بتحب',
    'بتعملي': 'بتعمل', 'تساوي': 'بتعمل', 'بتساوي': 'بتعمل', 'احكي': 'احكيلي', 'خبرني': 'احكيلي', 'قولي': 'احكيلي',
    'قلي': 'احكيلي', 'حكيلي': 'احكيلي', 'الرسام': 'الفنان', 'رسامك': 'رسمك', 'لاي': 'ليش', 'لماذا': 'ليش',
    'بدنا': 'بدي', 'حابب': 'بدي', 'نفسي': 'بدي', 'القهوه': 'قهوه', 'النكته': 'نكته', 'اسمك': 'اسمك',
  };

  /// عالدوار والدوار، بتعرفي وبتعرفوا وبتعرف: نفس الكلمة.
  static String _root(String w) {
    final bare = w.replaceFirst(RegExp(r'^(و?[عبه]?ال|لل)(?=.{3})'), '');
    final verb = bare.startsWith('بت') && bare.length > 5 ? bare.replaceFirst(RegExp(r'(ي|وا)$'), '') : bare;
    return _same[verb] ?? verb;
  }

  static List<String> _tokens(String s) {
    final all = [for (final w in _plain(s).split(' ')) if (w.isNotEmpty) _root(_same[w] ?? w)];
    final kept = all.where((w) => !_noise.contains(w)).toList();
    return kept.isEmpty ? all : kept;
  }
}

class Lookup {
  Lookup._(this.answer, this.examples, this.source);

  /// جواب جاهز، أو null يعني النموذج لازم يجاوب.
  final String? answer;
  final List<(String, String)> examples;
  final String source;
}

class _Entry {
  _Entry(this.questions, this.own)
      : tokens = [for (final q in questions) Knowledge._tokens(q)],
        plain = [for (final q in questions) Knowledge._plain(q)];
  final List<String> questions;
  final bool own;
  final List<List<String>> tokens;
  final List<String> plain;
  final List<String> answers = [];
}

/// بينظّف جواب النموذج: جملتين بالكتير، بلا رموز، وإذا طلع برّا الشخصية بيرجّع null.
String? cleanReply(String raw, {int maxSentences = 2}) {
  var t = raw.replaceAll(RegExp(r'<think>.*?(</think>|$)', dotAll: true), ' ');
  t = t.split(RegExp(r'\n\s*\n|\n\s*(?:سؤال|س|المستخدم)\s*:')).firstWhere((p) => p.trim().isNotEmpty, orElse: () => '');
  t = t.replaceAll(RegExp(r'\([^)]*\)|\[[^\]]*\]|\*[^*]{0,60}\*(?!\*)'), ' ');
  t = t.replaceFirst(RegExp(r'^\s*(?:جواب|ج|أبو حسام|أبو الشماغ الأحمر|أبو الشماغ|ست المانيكان|المانيكان|الغزال|النافورة)\s*:'), '');
  t = t.replaceAll(RegExp('["«»“”*#_`~]'), '').replaceAll(RegExp('[^\u0600-\u06FFA-Za-z0-9\\s.,!?:;،؛؟…-]'), ' ');
  t = t.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (RegExp('[\u0621-\u064A]').allMatches(t).length < 4) return null;
  if (RegExp('[A-Za-z]{3,}').hasMatch(t)) return null;
  if (RegExp('نموذج|لغوي|ذكاء اصطناعي|مساعد|جيس|جوجل|برنامج|كذكاء').hasMatch(t)) return null;
  final parts = RegExp(r'[^.!?؟…]+[.!?؟…]*').allMatches(t).map((m) => m[0]!.trim()).where((s) => s.length > 1).toList();
  final ended = [for (final s in parts) if (RegExp(r'[.!?؟…]$').hasMatch(s)) s];
  // آخر جملة مقطوعة (خلص عدد الكلمات): بنشيلها إذا في غيرها
  final use = (ended.isNotEmpty ? ended : parts).take(maxSentences).join(' ').trim();
  if (use.isEmpty) return null;
  if (use.length <= 190) return use;
  final cut = use.lastIndexOf(RegExp('[.!?؟،]'), 190);
  return cut > 40 ? '${use.substring(0, cut)}.' : null;
}
