import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:talking_walls/chat/knowledge.dart';

const walls = {
  'abu_husam': ('أبو حسام', 'Snarf و Colectivo Tlatoa'),
  'mannequin': ('ست المانيكان', 'يزن حلواني'),
  'shemagh': ('أبو الشماغ الأحمر', ''),
  'fountain': ('بنات نافورة دوار باريس', 'شارل أوغست لوبورغ'),
};

String read(String f) => File(f).readAsStringSync().replaceAll('\r\n', '\n');
Knowledge load(String id) =>
    Knowledge.parse(read('assets/brain/$id.txt'), read('assets/brain/common.txt'), name: walls[id]!.$1, artist: walls[id]!.$2);

void main() {
  final asks = <(String, String, Set<String>)>[];
  var to = <String>[];
  for (final l in read('test/questions.txt').split('\n').map((l) => l.trim())) {
    if (l.startsWith('@')) to = l == '@الكل' ? walls.keys.toList() : [l.substring(1)];
    if (!l.contains('=>') || l.startsWith('#')) continue;
    final [q, a] = l.split('=>');
    for (final id in to) {
      asks.add((id, q.trim(), {for (final s in a.split('|')) s.trim()}));
    }
  }

  for (final id in walls.keys) {
    test('$id: كل سؤال متوقع إله جوابه', () {
      final k = load(id);
      final wrong = <String>[];
      for (final (_, q, right) in asks.where((a) => a.$1 == id)) {
        final r = k.find(q);
        if (!right.contains(r.asked)) wrong.add('$q  ->  ${r.asked} [${r.source}]  بدل  ${right.join(' | ')}');
      }
      expect(wrong, isEmpty, reason: '\n${wrong.join('\n')}');
    });
  }

  for (final id in walls.keys) {
    test('$id: كل صيغة مكتوبة بتوصل لجوابها هي', () {
      final k = load(id);
      final owners = <String, Set<String>>{};
      for (final (form, first) in k.written) {
        owners.putIfAbsent(form, () => {}).add(first);
      }
      final wrong = [
        for (final MapEntry(key: form, value: right) in owners.entries)
          if (k.find(form) case final r when !right.contains(r.asked)) '$form  ->  ${r.asked} [${r.source}]  بدل  $right',
      ];
      expect(wrong, isEmpty, reason: '\n${wrong.join('\n')}');
    });
  }
}
