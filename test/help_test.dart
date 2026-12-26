import 'package:flutter_test/flutter_test.dart';
import 'package:talking_walls/controller/walls_controller.dart';

void main() {
  String? help(int seconds, {String reason = 'none', int fits = 0}) =>
      WallsController.helpFor(Duration(seconds: seconds), reason, fits, ['أبو حسام', 'ست المانيكان']);

  test('إذا الرسمة ما انعرفت، الشاشة بتقول للشخص شو يعمل', () {
    expect(help(1), isNull); // لسا بدري: التعليمات العادية
    expect(help(1, reason: 'insufficient_light'), contains('عتمة'));
    expect(help(1, reason: 'excessive_motion'), contains('ثبّت'));
    expect(help(5), contains('يعبّي الشاشة'));
    expect(help(5, fits: 7), contains('قرّب'));
    expect(help(20), allOf(contains('أبو حسام'), contains('ست المانيكان')));
  });
}
