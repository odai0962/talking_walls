// بيطلّع الكلمات اللي بأجوبة الحيطان ومش بقاموس اللفظ (lib/voice/lexicon.dart).
// المُشكِّل بيتولّاها، بس إذا كلمة لفظها غلط زيدها بالقاموس.
//     dart run tools/check_lexicon.dart
// ignore_for_file: avoid_print
import 'dart:convert';
import 'dart:io';

import 'package:talking_walls/voice/jordanian.dart';

void main() {
  final count = <String, int>{};
  void add(String t) {
    for (final w in JordanianPhonemizer.unknownWords(t)) {
      count[w] = (count[w] ?? 0) + 1;
    }
  }

  for (final f in Directory('assets/brain').listSync().whereType<File>()) {
    for (final l in f.readAsLinesSync()) {
      if (l.startsWith('ج:') || l.startsWith('يا:')) add(l.substring(l.indexOf(':') + 1).replaceAll(RegExp(r'\{\{[^}]*\}\}'), ' '));
    }
  }
  void walk(Object? j) {
    if (j is Map) {
      if (j['text'] is String) add(j['text'] as String);
      j.values.forEach(walk);
    } else if (j is List) {
      j.forEach(walk);
    }
  }

  walk((jsonDecode(File('assets/walls/walls.json').readAsStringSync()) as Map)['walls']);
  final words = count.keys.toList()..sort((a, b) => count[b]!.compareTo(count[a]!));
  print('${words.length} كلمة مش بالقاموس:');
  print(words.join(' '));
}
