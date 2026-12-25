// بيطلّع الكلمات اللي بأجوبة الحيطان ومش بقاموس اللفظ (lib/voice/lexicon.dart).
// المُشكِّل بيتولّاها، بس إذا كلمة لفظها غلط زيدها بالقاموس.
//     dart run tools/check_lexicon.dart
// ignore_for_file: avoid_print
import 'dart:convert';
import 'dart:io';

import 'package:talking_walls/voice/jordanian.dart';

void main() {
  final count = <String, int>{};
  void add(String t, {bool bedouin = false}) {
    for (final w in JordanianPhonemizer.unknownWords(t, bedouin: bedouin)) {
      count[w] = (count[w] ?? 0) + 1;
    }
  }

  // الحيطان اللي بتحكي بدوي
  final walls = ((jsonDecode(File('assets/walls/walls.json').readAsStringSync()) as Map)['walls'] as List).cast<Map<String, dynamic>>();
  bool speaksBedouin(Map<String, dynamic> w) => ((w['voice'] as Map?)?['local'] as Map?)?['dialect'] == 'bedouin';
  final bedouinFiles = {for (final w in walls) if (speaksBedouin(w)) w['brainFile']};

  for (final f in Directory('assets/brain').listSync().whereType<File>()) {
    for (final l in f.readAsLinesSync()) {
      if (l.startsWith('ج:') || l.startsWith('يا:')) add(l.substring(l.indexOf(':') + 1).replaceAll(RegExp(r'\{\{[^}]*\}\}'), ' '), bedouin: bedouinFiles.contains(f.uri.pathSegments.last));
    }
  }
  void walk(Object? j, bool bedouin) {
    if (j is Map) {
      if (j['text'] is String) add(j['text'] as String, bedouin: bedouin);
      for (final v in j.values) {
        walk(v, bedouin);
      }
    } else if (j is List) {
      for (final v in j) {
        walk(v, bedouin);
      }
    }
  }

  for (final w in walls) {
    walk(w, speaksBedouin(w));
  }
  final words = count.keys.toList()..sort((a, b) => count[b]!.compareTo(count[a]!));
  print('${words.length} كلمة مش بالقاموس:');
  print(words.join(' '));
}
