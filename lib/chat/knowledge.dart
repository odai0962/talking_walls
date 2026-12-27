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
    List<String> list(String l) => [for (final w in l.substring(l.indexOf(':') + 1).split('|')) if (w.trim().isNotEmpty) w.trim()];
    // "س: =كيفك" بملف الحيط: نفس صيغ السؤال المشترك (ومفاتيحه)، والجواب من عند الحيط
    final shared = <(List<String>, List<String>)>[];
    for (final l in common.split('\n').map((l) => l.trim())) {
      if (l.startsWith('س:')) shared.add((list(l), []));
      if (l.startsWith('مفتاح:') && shared.isNotEmpty) shared.last.$2.addAll(list(l));
    }
    final taken = <String>{};
    (List<String>, List<String>) forms(String q) {
      if (!q.startsWith('=')) return ([q], const []);
      final name = q.substring(1).trim();
      final same = shared.firstWhere((f) => f.$1.first == name,
          orElse: () => shared.firstWhere((f) => f.$1.contains(name), orElse: () => throw FormatException('ما في سؤال مشترك: $q')));
      taken.addAll(same.$1);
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
          final same = [for (final q in list(line)) forms(q)];
          final asked = [for (final f in same) ...f.$1];
          final dropped = !isOwn && asked.isNotEmpty && taken.contains(asked.first);
          if (isReal) {
            spoken.addAll(asked);
          } else {
            asked.removeWhere(spoken.contains);
          }
          cur = _Entry(asked, isOwn);
          for (final f in same) {
            cur.addTopics(f.$2);
          }
          if (asked.isNotEmpty && !dropped) entries.add(cur);
        } else if (line.startsWith('مفتاح:')) {
          cur?.addTopics(list(line));
        } else if (line.startsWith('@')) {
          cur = _Entry(list(line), isOwn);
          final known = guards.putIfAbsent(line.substring(1, line.indexOf(':')).trim(), () => cur!);
          // الحيط كتب أجوبته بس: الكلمات الممنوعة نفسها للكل
          known.borrow(cur);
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

  /// أجوبة كل سؤال اللي لسا ما انحكت: ما بنعيد شعر أو قصة قبل ما يخلصوا كلهم.
  final Map<_Entry, List<int>> _unsaid = {};
  final Map<_Entry, int> _lastAnswer = {};
  _Entry? _last;
  String? _lastSaid;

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

  /// كل صيغ الأسئلة المكتوبة، وأول صيغة بنفس السؤال (للفحص).
  Iterable<(String, String)> get written => _entries.expand((e) => e.questions.map((q) => (q, e.questions.first)));

  /// الدعوات، وشو السؤال اللي بتعزم عليه: "اسألني عن الثوب الشركسي يا عسل" ← "عن الثوب الشركسي".
  Iterable<(String, String)> get invitations => (_guards['اسألني']?.answers ?? const <String>[]).map((a) {
        var q = a.replaceFirst(RegExp(r'^.*?(اسألني|اسألنا|لي:|قلّي:|قول:)\s*'), '').split(RegExp('[،.]')).first.trim();
        if (vocative.isNotEmpty) q = q.replaceAll(vocative, ' ').trim();
        return (q.startsWith('عن ') ? 'احكيلي $q' : q, a);
      });

  /// هالكلمات بيكفّوا، والجواب معروف؟
  bool knows(String question) => _guard(question) == null && _match(question).$1 != null;

  /// "اسألني عن كذا"، بعد الجواب. null إذا الجواب نفسه فيه سؤال أو عزيمة، أو مش وقتها (حدا زعلان، أو مروّح).
  String? invitation() {
    final said = _lastSaid, about = _last, all = _guards['اسألني'];
    if (said == null || about == null || about.quiet || all == null || all.answers.isEmpty) return null;
    if (said.contains('؟') || said.contains('اسأل') || RegExp(r'(^|\s)(قل|قلّي|قول)( لي)?:').hasMatch(said)) return null;
    for (var i = 0; i < all.answers.length; i++) {
      final a = _choose(all);
      if (!about.topics.any((t) => _says(_plain(a), t))) return a;
    }
    return null;
  }

  Lookup find(String question) {
    final guard = _guard(question);
    if (guard != null) {
      _last = _lastSaid = null;
      return Lookup._(pick(guard == 'empty' ? 'مش فاهم' : guard), const [], guard);
    }
    final (entry, source, scored) = _match(question);
    if (entry != null) {
      // "شو قلت؟": نفس الجملة. "كمان": نفس السؤال، وجواب جديد
      final answer = source == 'عيد' ? _lastSaid! : _choose(entry);
      _last = entry;
      _lastSaid = answer;
      return Lookup._(answer, const [], 'قاعدة $source', entry.questions.first);
    }
    // الحيط كان سائل، وهاد الجواب: بيتفاعل معه
    final answered = _lastSaid?.contains('؟') ?? false;
    _last = _lastSaid = null;
    // أسئلة المعلومات (مين/وين/كم) اللي مش عنا جوابها: الصراحة أحسن من الاختراع
    final words = _tokens(question), first = words.first;
    // "بتعرف فلان"، بس مش "بتعرف تطبخ"
    final someone = first == 'بتعرف' && words.length > 1 && !words[1].startsWith('ت') && !_asking.contains(words[1]);
    final k = question.contains('بتعرف مين') || first == 'مين' || someone ? 'مين'
        : first == 'وين' ? 'وين'
        : const {'قديش', 'كم', 'ايمتي'}.contains(first) || words.contains('سعر') ? 'رقم'
        : answered && _guards.containsKey('رد') && !_asking.contains(first) ? 'رد' : null;
    if (k != null) return Lookup._(pick(k), const [], k);
    return Lookup._(null, [
      for (final s in scored.take(3))
        if (s.$1 >= _near) (s.$2.questions[s.$3], s.$2.answers.first),
    ], 'نموذج');
  }

  /// موضوع ما بنحكي فيه؟ الخطر والممنوع دايماً، والسياسة والدين إلا إذا كتبنا جواب لنفس السؤال ("احكيلي عن فلسطين").
  String? _guard(String question) {
    final words = _tokens(question);
    if (words.isEmpty) return 'empty';
    final text = _called(_plain(question));
    for (final g in const ['خطر', 'ممنوع']) {
      if (_hits(g, text)) return g;
    }
    final written = _entries.any((e) => e.tokens.any((q) => _equal(q, words)));
    for (final g in const ['سياسة', 'دين']) {
      if (!written && _hits(g, text)) return g;
    }
    return null;
  }

  /// أقرب سؤال مكتوب، وكيف لقيناه. null = ما بنعرف.
  (_Entry?, String, List<(double, _Entry, int)>) _match(String question) {
    final words = _tokens(question), plain = _plain(question), text = _called(plain);
    bool asks(String g) => _guards[g]?.plain.contains(text) ?? false;
    if (asks('عيد') && _last != null) return (_last, 'عيد', const []);
    if (asks('كمان')) {
      final more = _last != null && _last!.answers.length > 1 ? _last : _entries.where((e) => e.questions.contains('احكيلي حكاية')).firstOrNull;
      if (more != null) return (more, 'كمان', const []);
    }
    // تشابه كل كلمة معروفة مع أقرب كلمة بالسؤال: مرة وحدة، مش مع كل سؤال مكتوب
    final near = {
      for (final t in _df.keys)
        if (words.map((w) => _similar(w, t)).reduce(math.max) case final s when s > 0) t: s,
    };
    final weight = words.fold(0.0, (s, w) => s + _idf(w));
    final scored = <(double, _Entry, int)>[];
    for (final e in _entries) {
      var best = 0.0, at = 0;
      for (var i = 0; i < e.tokens.length; i++) {
        // نفس السؤال بالحرف بيغلب سؤال إله نفس الكلمات المهمة ("وش علومك" غير "شو يعني علومك")
        final s = _score(words, weight, near, e.tokens[i]) + (e.plain[i] == plain || e.plain[i] == text ? 0.05 : 0);
        if (s > best) (best, at) = (s, i);
      }
      if (best > 0) scored.add((best + (e.own ? 0.03 : 0), e, at));
    }
    scored.sort((a, b) => b.$1.compareTo(a.$1));
    // كلمة بتدلّ عالموضوع ("ثوب"، "القهوة"): الأطول أدق، وملف الحيط قبل المشترك
    _Entry? about;
    var key = '';
    for (final e in _entries) {
      for (final t in e.topics) {
        if (t.length > key.length && _says(text, t)) (about, key) = (e, t);
      }
    }
    if (scored.isNotEmpty && scored.first.$1 >= _sure) {
      final (score, top, at) = scored.first;
      // جملة طويلة فيها سؤالين: الموضوع الواضح بيغلب شبه بعيد
      final better = about != null && about != top && score < 0.9 && key.length > 4 && !_says(top.plain[at], key);
      if (!better) return (top, score.toStringAsFixed(2), scored);
    }
    if (about != null) return (about, 'موضوع $key', scored);
    return (null, '', scored);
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
    final t = _plain(text);
    return g.plain.any((w) => _says(t, w));
  }

  /// الكلمة موجودة بالجملة، لحالها أو مع "ال" و"بـ" و"هال"...
  static bool _says(String text, String word) {
    final t = ' $text ';
    if (!t.contains(word)) return false;
    return const ['', 'ال', 'و', 'وال', 'بال', 'عال', 'لل', 'ب', 'هال', 'ل', 'ع'].any((pre) => t.contains(' $pre$word '));
  }

  static bool _equal(List<String> a, List<String> b) =>
      a.length == b.length && Iterable<int>.generate(a.length).every((i) => a[i] == b[i]);

  String _choose(_Entry e) {
    if (e.answers.isEmpty) return pick('مش فاهم');
    var left = _unsaid[e] ?? const <int>[];
    if (left.isEmpty) {
      left = _unsaid[e] = [for (var i = 0; i < e.answers.length; i++) if (e.answers.length == 1 || i != _lastAnswer[e]) i];
    }
    return e.answers[_lastAnswer[e] = left.removeAt(_rnd.nextInt(left.length))];
  }

  final Map<String, double> _idfs = {};
  double _idf(String t) => _idfs[t] ??= math.log(1 + _count / (1 + (_df[t] ?? 0)));

  /// [weight]: وزن كلمات السؤال [a]. [near]: كلمات معروفة قريبة منها.
  double _score(List<String> a, double weight, Map<String, double> near, List<String> b) {
    var hit = 0.0, own = 0.0;
    for (final y in b) {
      final w = _idf(y);
      own += w;
      hit += 2 * w * (near[y] ?? 0);
    }
    final total = weight + own;
    if (hit == 0 || total == 0) return 0;
    final both = math.min(1.0, hit / total);
    // كل كلمات السؤال المكتوب موجودة بكلامه، ومعها زيادة: "أنا زعلان" جوّا "أنا زعلان اليوم من الشغل"
    if (b.length < 2 && (a.length > 3 || !_social.contains(b.first))) return both;
    final cover = math.min(1.0, hit / 2 / own);
    return cover < 0.95 ? both : math.max(both, 0.6 * cover + 0.4 * both);
  }

  static final Map<String, int> _masks = {};
  static int _letters(String w) =>
      _masks[w] ??= w.codeUnits.fold<int>(0, (m, c) => m | 1 << (c & 63));
  static int _bits(int x) {
    var n = 0;
    for (; x != 0; x &= x - 1) {
      n++;
    }
    return n;
  }

  /// تشابه كلمتين (تحويل الصوت لنص بيغلط بحرف أو حرفين).
  static double _similar(String a, String b) {
    if (a == b) return 1;
    final long = math.max(a.length, b.length);
    if (long < 4 || (a.length - b.length).abs() > 2) return 0;
    // كل غلطة بتغيّر حرفين بالكتير: كلمتين حروفهم بعيدة ما بدهم حساب
    if (_bits(_letters(a) ^ _letters(b)) > 2 * (long * 0.3).floor()) return 0;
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
      .replaceAll(RegExp('(?<![\u0621-\u064A])بأي(?= )'), 'ب أي').replaceAll(RegExp('(?<![\u0621-\u064A])وبأي(?= )'), 'و ب أي') // "بأي سنة" مش "باي"
      .replaceAll(RegExp('[أإآ]'), 'ا')
      .replaceAll('ى', 'ي')
      .replaceAll('ة', 'ه')
      .replaceAll('ؤ', 'و')
      .replaceAll('ئ', 'ي')
      .replaceAll(RegExp('[^\u0621-\u064Aa-z0-9 ]'), ' ')
      .replaceAll(RegExp(' +'), ' ')
      .replaceAll(RegExp('(?<![\u0621-\u064A])باي(?= (سنه|شهر|يوم|وقت|ساعه|شارع|مكان|مدينه|بلد|منطقه|حاره|لون|عمر|لغه|لهجه|طريقه)( |\$))'), 'ب اي')
      .trim();

  // "يا شيخ"، "يا أبو حسام": مناداة، مش جزء من السؤال
  static final _call = RegExp('(^| )يا (?:ست المانيكان|ابو الشماغ الاحمر|ابو الشماغ|ابو حسام|ابو حسن|بنات النافوره|شيخنا|شيخ|حجي|حج|حاج|'
      'عمو|عمي|عم|خالتي|خاله|خالو|خالي|خال|ستي|ست|مانيكان|بنات|بنت|صبايا|حلوات|حلوين|حلوه|حلو|قمر|عسل|غاليه|غالي|كبير|ختيار|زلمه|رجال|'
      'نشمي|نشميه|بدوي|ضيفنا|صاحبي|صديقي|حبيبي|حبيبتي|اخوي|اخي|خوي|معلم|استاذ|سيدي|جدو|جدي|جماعه)(?= |\$)');
  static String _called(String plain) {
    final t = plain.replaceAll(_call, ' ').replaceAll(RegExp(' +'), ' ').trim();
    return t.isEmpty ? plain : t;
  }

  // كلمة لحالها بتكفّي، حتى لو بعدها اسم: "مرحبا أبو حسام"
  static const _social = {
    'مرحبا', 'اهلين', 'هاي', 'هالو', 'مراحب', 'سلام', 'صباحو', 'شكرا', 'يسلمو', 'مشكور', 'باي', 'قوك', 'عوافي', 'كفو', 'تشرفنا', 'برافو',
  };

  static const _asking = {'شو', 'مين', 'وين', 'كيف', 'ليش', 'قديش', 'كم', 'ايمتي', 'هل', 'اي', 'احكيلي', 'بتعرف', 'ممكن'};

  // كلمات ما بتفرق بالمعنى
  static const _noise = {
    'يا', 'عمي', 'عمو', 'ابو', 'حسن', 'صاحبي', 'حلو', 'طيب', 'هلق', 'هلا', 'بس', 'اه', 'يعني', 'لو', 'سمحت',
    'ممكن', 'بالله', 'والله', 'هيك', 'كمان', 'انه', 'و', 'هاد', 'هاي', 'هون', 'في', 'كتير', 'جدا', 'هو', 'هي', 'خالتي', 'حبيبي',
    'لي', 'لنا', 'الي', 'يوم', 'شوي', 'لسا', 'هسا', 'اسا', 'هسع', 'طب', 'بالزبط', 'لوسمحت', 'رجاء',
  };
  // صيغ مختلفة لنفس الكلمة
  static const _same = {
    'ايش': 'شو', 'وش': 'شو', 'شنو': 'شو', 'ماذا': 'شو', 'ما': 'ما', 'اين': 'وين', 'من': 'من', 'كيفك': 'كيف',
    'اديش': 'قديش', 'قديه': 'قديش', 'انتي': 'انت', 'انتا': 'انت', 'بتعرفي': 'بتعرف', 'بتحبي': 'بتحب',
    'بتعملي': 'بتعمل', 'تساوي': 'بتعمل', 'تسوي': 'بتعمل', 'تسوين': 'بتعمل', 'بتساوي': 'بتعمل', 'احكي': 'احكيلي', 'خبرني': 'احكيلي', 'قولي': 'احكيلي',
    'قلي': 'احكيلي', 'حكيلي': 'احكيلي', 'الرسام': 'الفنان', 'رسامك': 'رسمك', 'لاي': 'ليش', 'لماذا': 'ليش',
    'سولف': 'احكيلي', 'سولفلي': 'احكيلي', 'سولفي': 'احكيلي', 'احكولي': 'احكيلي', 'احكيلنا': 'احكيلي', 'احكولنا': 'احكيلي', 'حدثني': 'احكيلي',
    'حدثيني': 'احكيلي', 'اخبرني': 'احكيلي', 'اخبريني': 'احكيلي', 'خبريني': 'احكيلي', 'خبرينا': 'احكيلي', 'احكو': 'احكيلي', 'قولو': 'احكيلي', 'قول': 'احكيلي',
    'متي': 'ايمتي', 'امتي': 'ايمتي', 'منو': 'مين', 'انتو': 'انت', 'انتم': 'انت', 'انتوا': 'انت', 'اسمكم': 'اسمك', 'قصتكم': 'قصتك', 'حالكم': 'حالك',
    'رسمكم': 'رسمك', 'رسمني': 'رسمك', 'رسموكي': 'رسموك', 'رسموكم': 'رسموك', 'عمركم': 'عمرك', 'عندكم': 'عندك', 'رايكم': 'رايك', 'رايكن': 'رايك', 'اريد': 'بدي', 'ابغى': 'بدي', 'ودي': 'بدي',
    'عنكم': 'عنك', 'القصه': 'قصه', 'الشعر': 'شعر',
    'بدنا': 'بدي', 'حابب': 'بدي', 'نفسي': 'بدي', 'القهوه': 'قهوه', 'النكته': 'نكته', 'اسمك': 'اسمك',
  };

  /// عالدوار والدوار، بتعرفي وبتعرفوا وبتعرف: نفس الكلمة.
  static String _root(String w) {
    final bare = w.replaceFirst(RegExp(r'^(و?[عبه]?ال|لل)(?=.{3})'), '');
    final verb = bare.startsWith('بت') && bare.length > 5 ? bare.replaceFirst(RegExp(r'(ي|وا)$'), '') : bare;
    return _same[verb] ?? verb;
  }

  static List<String> _tokens(String s) {
    final all = [for (final w in _called(_plain(s)).split(' ')) if (w.isNotEmpty) _root(_same[w] ?? w)];
    // السمع بيكتب "مين رسمك" أحياناً "من رسمك"
    if (all.length > 1 && all.first == 'من' && !const {'وين', 'شو', 'ايمتي', 'زمان', 'اي', 'هون', 'عمان', 'كم', 'قديش'}.contains(all[1])) all.first = 'مين';
    if (all.length > 1 && all.first == 'ما' && const {'اسمك', 'هو', 'هي', 'رايك', 'قصتك', 'قصه'}.contains(all[1])) all.first = 'شو';
    final kept = all.where((w) => !_noise.contains(w)).toList();
    return kept.isEmpty ? all : kept;
  }
}

class Lookup {
  Lookup._(this.answer, this.examples, this.source, [this.asked]);

  /// جواب جاهز، أو null يعني النموذج لازم يجاوب.
  final String? answer;
  final List<(String, String)> examples;
  final String source;

  /// السؤال المكتوب اللي أخدنا جوابه.
  final String? asked;
}

class _Entry {
  _Entry(this.questions, this.own)
      : tokens = [for (final q in questions) Knowledge._tokens(q)],
        plain = [for (final q in questions) Knowledge._plain(q)];
  final List<String> questions;
  final bool own;
  final List<List<String>> tokens;
  final List<String> plain;

  /// "مفتاح: ثوب | الأثواب": كلمات بتكفّي لنعرف الموضوع، حتى لو السؤال مكتوب بشكل ما توقعناه.
  final List<String> topics = [];
  void addTopics(List<String> words) => topics.addAll(words.map(Knowledge._plain));

  /// ما بنقول "اسألني عن الثوب" لواحد زعلان أو مروّح.
  late final bool quiet = questions.any(const {
    'مع السلامة', 'تصبح على خير', 'لأ', 'مات جدي', 'أنا زعلان', 'أنا تعبان', 'أنا لحالي', 'أنا خايف', 'أنا مريض', 'حبيبي تركني',
    'تخانقت مع صاحبي', 'آه', 'إنت بشع', 'سيارتي خربت', 'بدي أبطل دخان', 'أنا مكتئب', 'أمي زعلانة مني', 'رسبت بالامتحان', 'في زلزال', 'كيف أنام منيح', 'وين الحمام',
  }.contains);
  final List<String> answers = [];

  void borrow(_Entry shared) {
    if (questions.isNotEmpty) return;
    questions.addAll(shared.questions);
    tokens.addAll(shared.tokens);
    plain.addAll(shared.plain);
  }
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
