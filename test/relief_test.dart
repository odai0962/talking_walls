import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

/// ملف العمق لازم ينقرأ على أندرويد وآيفون بنفس الترتيب (شوف tools/prepare_wall.py).
void main() {
  final files = Directory('assets/walls').listSync().whereType<File>().where((f) => f.path.endsWith('.relief'));

  test('في ملف عمق واحد على الأقل', () => expect(files, isNotEmpty));

  for (final file in files) {
    test('ملف العمق سليم: ${file.uri.pathSegments.last}', () {
      final bytes = file.readAsBytesSync();
      final b = ByteData.sublistView(bytes);
      final kind = String.fromCharCodes(bytes.take(4));
      expect(kind, anyOf('TWR1', 'TWR2'));
      final nx = b.getUint16(4, Endian.little), ny = b.getUint16(6, Endian.little);
      final mw = b.getUint16(8, Endian.little), mh = b.getUint16(10, Endian.little);
      final n = nx * ny;
      expect(bytes.length, 12 + n * 6 + n * 3 + (kind == 'TWR2' ? n * 5 : 0) + mw * mh);
      // أرقام المثلثات 16 بت على الموبايل
      expect(n, lessThan(65536));

      var highest = 0;
      for (var i = 0; i < n; i++) {
        final d = b.getUint16(12 + i * 2, Endian.little);
        if (d > highest) highest = d;
      }
      expect(highest / 65535, greaterThan(0.7));

      // الشخص بالنص، وزوايا الصورة من فوق حيط
      final mask = bytes.sublist(bytes.length - mw * mh);
      expect(mask[(mh ~/ 2) * mw + mw ~/ 2], greaterThan(200));
      expect(mask.first, lessThan(20));
      expect(mask[mw - 1], lessThan(20));
    });
  }
}
