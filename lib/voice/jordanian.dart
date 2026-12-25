import 'lexicon.dart';
import 'tashkeel.dart';

/// بيحوّل نص عربي عادي لأصوات (IPA) بلفظ أردني عمّاني، عشان الصوت المحلي يحكيها.
///
/// الخطوات: أرقام لكلمات ← قاموس الكلمات العامية (lexicon.dart) ← المُشكِّل للباقي
/// ← شيل حركات الإعراب ← لفظ أردني (ق=ء، ة=ـة/ـه، ال=il، بيت=bēt) ← نبرة.
class JordanianPhonemizer {
  JordanianPhonemizer(this._tashkeel);

  final Tashkeel _tashkeel;

  /// جملة = سلسلة أصوات. الفواصل بتضل جوّا الجملة عشان الصوت ياخد نَفَس.
  List<String> call(String text, PhonemeStyle style, {bool bedouin = false}) {
    _bedouin = bedouin;
    final out = <String>[];
    for (final s in _sentences(normalize(text))) {
      final p = _sentence(s, style);
      if (p.isNotEmpty) out.add(p);
    }
    return out;
  }

  /// الكلمات اللي مش بالقاموس (لأداة الفحص tools/check_lexicon.dart).
  static List<String> unknownWords(String text, {bool bedouin = false}) {
    _bedouin = bedouin;
    return [
      for (final m in _word.allMatches(normalize(text)))
        if (lookup(m[0]!) == null) m[0]!,
    ];
  }

  /// لهجة البدو: ق مثل الجيم المصرية (گهوة)، ض مثل ظ، ة = a دايماً، وكلمات زيادة (bedouinLexicon).
  static bool _bedouin = false;

  static final _word = RegExp('[\u0621-\u0652]+');
  static final _marks = RegExp('[\u064B-\u0652]');

  static String key(String w) => w
      .replaceAll(_marks, '')
      .replaceAll(RegExp('[أإآ]'), 'ا')
      .replaceAll('ى', 'ي')
      .replaceAll('ة', 'ه');

  static final _doubledY = RegExp('ي[\u064B-\u0650\u0652]*\u0651[\u064B-\u0650\u0652]*\$');

  /// نفس key بس بيفرّق بين ي وى، وبين ة وه، وبين في وفيّ.
  static String exactKey(String w) =>
      w.replaceAll(_marks, '').replaceAll(RegExp('[أإآ]'), 'ا') + (_doubledY.hasMatch(w) ? '\u0651' : '');

  static String? _entry(String k) =>
      (_bedouin ? bedouinLexicon['=$k'] ?? bedouinLexicon[key(k)] : null) ?? lexicon['=$k'] ?? lexicon[key(k)];

  static String normalize(String text) {
    var t = text.replaceAll('\u0640', '').replaceAll(RegExp('[\u200B-\u200F\u202A-\u202E]'), '');
    for (final p in phrases.entries) {
      t = t.replaceAll(p.key, p.value);
    }
    t = t.replaceAllMapped(RegExp('[٠-٩]'), (m) => '${m[0]!.codeUnitAt(0) - 0x660}');
    t = t.replaceAllMapped(RegExp(r'\d+'), (m) => ' ${numberWords(int.tryParse(m[0]!) ?? 0)} ');
    t = t.replaceAllMapped(RegExp("[A-Za-z\u00C0-\u024F']+"), (m) => _latin(m[0]!));
    return t.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  static List<String> _sentences(String t) => t
      .split(RegExp(r'(?<=[.!?؟\n…])'))
      .map((s) => s.trim())
      .where((s) => s.contains(_word))
      .toList();

  static String? lookup(String w) {
    final k = exactKey(w);
    final direct = _entry(k);
    if (direct != null) return direct;
    for (final p in _prefixes.entries) {
      if (k.length - p.key.length < 2 || !k.startsWith(p.key)) continue;
      final rest = _entry(k.substring(p.key.length));
      if (rest == null) continue;
      // واحكيلي -> wiħkīli مش wʔiħkīli
      if (p.key == 'و' && rest.startsWith('إِ')) return 'وِ${rest.substring(2)}';
      return '${p.value}$rest';
    }
    for (final s in _suffixes.entries) {
      if (s.key.length == 1 && k.length < 5) continue;
      if (k.length - s.key.length < 3 || !k.endsWith(s.key)) continue;
      final base = _entry(k.substring(0, k.length - s.key.length));
      if (base != null && !base.endsWith('ة')) return '$base${s.value}';
    }
    return null;
  }

  static const _suffixes = {'ها': 'هَا', 'هم': 'هُم', 'نا': 'نَا', 'كم': 'كُم', 'ني': 'نِي', 'ك': 'َك', 'ي': 'ِي'};

  // "ل" كبيرة (L) = أداة التعريف، بتندمج مع الحروف الشمسية.
  static const _prefixes = {
    'وال': 'وِL', 'بال': 'بِL', 'عال': 'عَL', 'هال': 'هَL', 'فال': 'فِL', 'كال': 'كَL',
    'ولل': 'وْلَL', 'لل': 'لَL', 'ال': 'L', 'وب': 'وْب', 'و': 'وْ', 'ف': 'فَ', 'ب': 'بِ', 'ل': 'لَ', 'ع': 'عَ',
  };

  String _sentence(String s, PhonemeStyle style) {
    final words = _word.allMatches(s).toList();
    // المُشكِّل بيشوف الجملة كلها، وكلمات القاموس تلميح إله.
    // إذا كل الكلمات بالقاموس ما في داعي نشغّله (أسرع).
    final needed = words.any((w) => lookup(w[0]!) == null && !w[0]!.contains(_marks));
    final diac = needed ? _word.allMatches(_tashkeel(s)).map((m) => m[0]!).toList() : const <String>[];
    final b = StringBuffer();
    var at = 0;
    var prevVowelEnd = false;
    for (var i = 0; i < words.length; i++) {
      final gap = s.substring(at, words[i].start);
      at = words[i].end;
      final pause = _punct(gap);
      if (b.isNotEmpty) b.write(pause.isEmpty ? ' ' : '$pause ');
      if (pause.isNotEmpty) prevVowelEnd = false;
      final raw = words[i][0]!;
      final fromLex = lookup(raw);
      final hasOwnMarks = raw.contains(_marks);
      final next = i + 1 < words.length ? key(words[i + 1][0]!) : '';
      final linked = i + 1 < words.length && _punct(s.substring(words[i].end, words[i + 1].start)).isEmpty;
      List<_Cell> cells;
      if (fromLex != null) {
        cells = _parse(fromLex);
      } else {
        cells = _guess(raw, hasOwnMarks ? raw : (i < diac.length ? diac[i] : raw));
      }
      final construct = linked && next.startsWith('ال') && !next.startsWith('اللي') && !key(raw).contains(RegExp('^[وبعهفك]?ال'));
      final ph = _phones(cells, construct: construct);
      if (ph.isEmpty) continue;
      // "il" بعد حركة بتصير "l": عمّي الحلو -> ʕammi lħilu
      if (prevVowelEnd && ph.length > 1 && ph.first == 'i' && cells.first.c == 'L') {
        ph.removeAt(0);
        _stem--;
      }
      b.write(_render(ph, style, from: _stem, stressed: !_weak.contains(key(raw))));
      prevVowelEnd = _isVowel(ph.last);
    }
    final end = _punct(s.substring(at));
    b.write(end.isEmpty ? '.' : end);
    return b.toString();
  }

  static const _weak = {'من', 'في', 'ع', 'يا', 'فيه'};

  static String _punct(String gap) {
    if (gap.contains(RegExp('[؟?]'))) return '?';
    if (gap.contains('!')) return '!';
    if (gap.contains(RegExp('[.…]'))) return '.';
    if (gap.contains(RegExp('[،,؛;:\n]'))) return ',';
    return '';
  }

  // ---------- كلمات مش بالقاموس ----------

  static List<_Cell> _guess(String raw, String marked) {
    var cells = _parse(marked);
    final k = key(raw);
    // أداة التعريف
    final art = RegExp('^([وبعهفك]?)ال(?=.{2})').firstMatch(k);
    var head = <_Cell>[];
    if (art != null) {
      final p = art[1]!;
      if (p.isNotEmpty) head.add(_Cell(p, v: p == 'ع' || p == 'ه' || p == 'ك' ? 'a' : 'i'));
      head.add(_Cell('L'));
      cells = cells.sublist(p.isEmpty ? 2 : 3);
    } else if (RegExp('^لل(?=.{2})').hasMatch(k)) {
      head = [_Cell('ل', v: 'a'), _Cell('L')];
      cells = cells.sublist(2);
    }
    if (cells.isEmpty) return head;
    // حركة آخر الكلمة إعراب، ما بتنلفظ بالعامية (إلا التنوين على ألف: شكراً)
    final last = cells.last;
    if (last.v == 'an' && last.c != 'ا' && last.c != 'ء') last.v = '';
    if (last.v != 'an') last.v = '';
    if (cells.length > 1 && cells.last.c == 'ا' && cells[cells.length - 2].v == 'an') {
      cells.last.v = 'an';
      cells[cells.length - 2].v = 'a';
    }
    final n = cells.length;
    if (n >= 4 && last.c == 'ك' && cells[n - 2].v.length == 1) cells[n - 2].v = 'a';
    if (n >= 4 && last.c == 'ه' && !raw.endsWith('ة') && cells[n - 2].v.length == 1) {
      cells[n - 2].v = 'o';
      cells.removeLast();
    }
    // أحياء، سماء: الهمزة الأخيرة ما بتنلفظ
    if (n >= 4 && last.c == 'ء' && cells[n - 2].c == 'ا') cells.removeLast();
    if (art == null) {
      if (RegExp('^وب[تني].{2,}').hasMatch(k)) {
        head = [_Cell('و')];
        cells = cells.sublist(1);
      }
      cells = _verb(cells);
    }
    return [...head, ...cells];
  }

  /// بتعرف، بنقعد، بيحكي: ب + (ت/ن/ي) + الفعل.
  static List<_Cell> _verb(List<_Cell> c) {
    if (c.length < 4 || c[0].c != 'ب' || !'تني'.contains(c[1].c)) return c;
    final rest = c.sublist(2);
    final weak = 'اوي'.contains(rest[1].c);
    // بتجنن: btijannin
    if (rest.length == 3 && rest[1].c == rest[2].c) {
      rest[0].v = 'a';
      rest[1]
        ..shadda = true
        ..v = 'i';
    } else if (rest.length >= 3 && !weak && !rest[1].shadda && !rest[0].shadda) {
      rest[0].v = '';
      if (rest[1].v.isEmpty) rest[1].v = 'i';
      return [_Cell('ب', v: c[1].c == 'ي' ? 'i' : ''), if (c[1].c != 'ي') _Cell(c[1].c, v: 'i'), ...rest];
    }
    return [_Cell('ب', v: 'i'), if (c[1].c != 'ي') _Cell(c[1].c), ...rest];
  }

  static List<_Cell> _parse(String w) {
    final out = <_Cell>[];
    for (var i = 0; i < w.length; i++) {
      final ch = w[i];
      final v = _vowelMarks[ch];
      if (v != null) {
        if (out.isEmpty) continue;
        if (v == 'ː') {
          out.last.shadda = true;
        } else {
          out.last.v = v;
        }
      } else if (ch == 'ْ') {
        if (out.isNotEmpty) out.last.quiet = true;
      } else {
        out.add(_Cell(ch));
      }
    }
    return out;
  }

  static const _vowelMarks = {
    'َ': 'a', 'ُ': 'u', 'ِ': 'i', 'e': 'e', 'o': 'o', 'ّ': 'ː', 'ً': 'an', 'ٌ': '', 'ٍ': '',
  };

  // ---------- حروف -> أصوات ----------

  static const _cons = {
    'ء': 'ʔ', 'أ': 'ʔ', 'إ': 'ʔ', 'ؤ': 'ʔ', 'ئ': 'ʔ', 'ب': 'b', 'ت': 't', 'ث': 'θ', 'ج': 'dʒ',
    'ح': 'ħ', 'خ': 'χ', 'د': 'd', 'ذ': 'ð', 'ر': 'r', 'ز': 'z', 'س': 's', 'ش': 'ʃ', 'ص': 'S',
    'ض': 'D', 'ط': 'T', 'ظ': 'Z', 'ع': 'ʕ', 'غ': 'ɣ', 'ف': 'f', 'ق': 'ق', 'ك': 'k', 'ل': 'l',
    'م': 'm', 'ن': 'n', 'ه': 'h', 'و': 'w', 'ي': 'j', 'Q': 'q', 'G': 'ɡ', 'W': 'w', 'Y': 'j', 'پ': 'b', 'ڤ': 'f',
  };
  static const _sun = 'تثدذرزسشصضطظلن';

  /// وين بيبدأ أصل الكلمة بعد أداة التعريف (النبرة ما بتيجي على "ال").
  static int _stem = 0;

  static List<String> _phones(List<_Cell> cells, {bool construct = false}) {
    final out = <String>[];
    _stem = 0;
    for (var i = 0; i < cells.length; i++) {
      final x = cells[i];
      final prev = i > 0 ? cells[i - 1] : null;
      final next = i + 1 < cells.length ? cells[i + 1] : null;
      final isLast = next == null;
      if (x.c == 'L') {
        if (out.isEmpty) out.add('i');
        if (next != null && _sun.contains(next.c)) {
          if (!next.shadda) out.add(_cons[next.c]!);
        } else {
          out.add('l');
        }
        _stem = out.length;
        continue;
      }
      if (x.c == 'ة') {
        final back = prev != null && 'حخعغقصضطظرهQ'.contains(prev.c);
        if (out.isNotEmpty && _isVowel(out.last)) out.removeLast();
        if (construct) {
          out.addAll(['i', 't']);
        } else {
          out.add(back || _bedouin || prev?.c == 'ا' ? 'a' : 'e');
        }
        continue;
      }
      if (x.c == 'آ') {
        out.addAll(['ʔ', 'aː']);
        continue;
      }
      if (x.c == 'ا' || x.c == 'ى') {
        if (i == 0) {
          out.addAll(['ʔ', x.v.isEmpty ? 'i' : x.v]);
        } else if (x.v == 'an') {
          if (out.isNotEmpty && _isVowel(out.last)) out.removeLast();
          out.addAll(['a', 'n']);
        } else if (prev!.c == 'و' && isLast && out.isNotEmpty && out.last.startsWith('u')) {
          // راحوا: ألف ساكتة
        } else {
          if (out.isNotEmpty && _isShort(out.last)) out.removeLast();
          out.add('aː');
        }
        continue;
      }
      final glide = x.c == 'و' || x.c == 'ي';
      if (glide && i > 0 && !x.shadda && x.v.isEmpty && prev!.c != 'L' && prev.c != 'ا') {
        final long = x.c == 'و' ? 'uː' : 'iː';
        final mid = x.c == 'و' ? 'oː' : 'eː';
        final p = out.isEmpty ? '' : out.last;
        if (p == 'a') {
          // أَوْلاد / أَيْوا بتضل aw / aj، وبَيْت/يَوْم بتصير ē / ō
          if (prev.c == 'أ' && x.quiet) {
            out.add(x.c == 'و' ? 'w' : 'j');
          } else {
            out.last = mid;
          }
        } else if (_isShort(p)) {
          out.last = long;
        } else if (!_isVowel(p)) {
          out.add(long);
        } else {
          out.add(x.c == 'و' ? 'w' : 'j');
        }
        continue;
      }
      final p = _cons[x.c];
      if (p == null) continue;
      out.add(p);
      if (x.shadda) out.add(p);
      if (x.v == 'an') {
        out.addAll(['a', 'n']);
      } else if (x.v.isNotEmpty) {
        out.add(x.v);
      }
    }
    // آخر الكلمة: الحركة الطويلة بتقصر (عمّي، أنا) إلا إذا الكلمة مقطع واحد (شو، ما)
    if (out.length > 1 && out.where(_isVowel).length > 1 && out.last.endsWith('ː')) {
      out.last = out.last.substring(0, 1);
    }
    return out;
  }

  static bool _isVowel(String p) => 'aiueo'.contains(p[0]);
  static bool _isShort(String p) => p.length == 1 && _isVowel(p);

  // ---------- نبرة وكتابة ----------

  static String _render(List<String> ph, PhonemeStyle st, {int from = 0, bool stressed = true}) {
    final vowels = [for (var i = from; i < ph.length; i++) if (_isVowel(ph[i])) i];
    var stress = -1;
    if (stressed && vowels.isNotEmpty) {
      final last = vowels.last;
      final coda = ph.length - 1 - last;
      if (vowels.length == 1 || (ph[last].endsWith('ː') && coda >= 1) || coda >= 2) {
        stress = last;
      } else {
        final pen = vowels[vowels.length - 2];
        final heavy = ph[pen].endsWith('ː') || last - pen - 1 >= 2;
        stress = heavy || vowels.length == 2 ? pen : vowels[vowels.length - 3];
      }
    }
    final b = StringBuffer();
    for (var i = 0; i < ph.length; i++) {
      var p = ph[i];
      if (p == 'ق') p = _bedouin ? 'ɡ' : 'ʔ';
      if (p == 'D' && _bedouin) p = 'Z';
      if (_isVowel(p)) {
        if (i == stress) b.write('ˈ');
        final emph = i > 0 && 'SDTZ'.contains(ph[i - 1][0]);
        var q = st.vowels[p] ?? p;
        if (emph && st.emphaticDot && !st.vowels.containsKey(p)) q = '${q[0]}.${q.substring(1)}';
        b.write(q);
      } else if (i > 0 && ph[i - 1] == ph[i] && st.longConsonants) {
        b.write('ː');
      } else {
        b.write(st.consonants[p] ?? p);
      }
    }
    return b.toString();
  }

  // ---------- أرقام وأحرف إنجليزي ----------

  static const _ones = [
    'صفر', 'واحد', 'تنين', 'تلاتة', 'أربعة', 'خمسة', 'ستة', 'سبعة', 'تمانية', 'تسعة', 'عشرة',
    'احدعش', 'اطنعش', 'تلتطعش', 'اربعطعش', 'خمستعش', 'ستطعش', 'سبعطعش', 'تمنتعش', 'تسعتعش',
  ];
  static const _tens = ['', '', 'عشرين', 'تلاتين', 'أربعين', 'خمسين', 'ستين', 'سبعين', 'تمانين', 'تسعين'];
  static const _hundreds = ['', 'مية', 'ميتين', 'تلتمية', 'أربعمية', 'خمسمية', 'ستمية', 'سبعمية', 'تمنمية', 'تسعمية'];

  static String numberWords(int n) {
    if (n < 0 || n > 999999) return 'كتير';
    if (n < 20) return _ones[n];
    if (n < 100) return n % 10 == 0 ? _tens[n ~/ 10] : '${_ones[n % 10]} و${_tens[n ~/ 10]}';
    if (n < 1000) return n % 100 == 0 ? _hundreds[n ~/ 100] : '${_hundreds[n ~/ 100]} و${numberWords(n % 100)}';
    final t = n ~/ 1000, r = n % 1000;
    final head = t == 1 ? 'ألف' : t == 2 ? 'ألفين' : t <= 10 ? '${numberWords(t)} آلاف' : '${numberWords(t)} ألف';
    return r == 0 ? head : '$head و${numberWords(r)}';
  }

  static String _latin(String w) {
    final known = latinNames[w.toLowerCase()];
    if (known != null) return known;
    const m = {
      'a': 'ا', 'b': 'ب', 'c': 'ك', 'd': 'د', 'e': 'ي', 'f': 'ف', 'g': 'ج', 'h': 'ه', 'i': 'ي', 'j': 'ج',
      'k': 'ك', 'l': 'ل', 'm': 'م', 'n': 'ن', 'o': 'و', 'p': 'ب', 'q': 'ك', 'r': 'ر', 's': 'س', 't': 'ت',
      'u': 'و', 'v': 'ف', 'w': 'و', 'x': 'كس', 'y': 'ي', 'z': 'ز',
    };
    return w.toLowerCase().split('').map((c) => m[c] ?? '').join();
  }
}

/// كل صوت متدرّب على كتابة أصوات شوي مختلفة.
class PhonemeStyle {
  const PhonemeStyle({
    this.consonants = const {},
    this.vowels = const {},
    this.emphaticDot = false,
    this.longConsonants = false,
  });

  final Map<String, String> consonants;
  final Map<String, String> vowels;
  final bool emphaticDot;
  final bool longConsonants;

  static const kareem = PhonemeStyle(
    consonants: {'S': 's\u032A', 'D': 'dˤ', 'T': 't\u032A', 'Z': 'ðˤ'},
    // هاد الصوت ما تدرّب على ē و ō، وهيك طلعوا أوضح إشي بالتجربة
    vowels: {'eː': 'aj', 'oː': 'aw'},
    emphaticDot: true,
  );
  static const nabra = PhonemeStyle(
    consonants: {'S': 's', 'D': 'd', 'T': 't', 'Z': 'ð', 'dʒ': 'ʤ'},
  );
}

class _Cell {
  _Cell(this.c, {this.v = ''});
  final String c;
  String v;
  bool shadda = false;
  bool quiet = false;
}
