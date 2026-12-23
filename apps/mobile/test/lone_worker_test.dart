import 'package:avoir_campo/lone_worker.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final t0 = DateTime(2026, 12, 23, 10);
  DateTime at(int s) => t0.add(Duration(seconds: s));

  test('golpe y 30 s de quietud = caída', () {
    final d = FallDetector();
    expect(d.add(0, 0, 30, at(0)), isFalse); // golpe de ~3 g
    var fell = false;
    for (var s = 1; s <= 31; s++) {
      fell = d.add(0, 0, 9.8, at(s)) || fell;
    }
    expect(fell, isTrue);
  });

  test('golpe y sigue moviéndose = no es caída', () {
    final d = FallDetector();
    d.add(0, 0, 30, at(0));
    var fell = false;
    for (var s = 1; s <= 40; s++) {
      fell = d.add(0, 0, s.isEven ? 9.8 : 14, at(s)) || fell;
    }
    expect(fell, isFalse);
  });

  test('sin golpe no hay caída aunque esté quieto', () {
    final d = FallDetector();
    var fell = false;
    for (var s = 0; s <= 60; s++) {
      fell = d.add(0, 0, 9.8, at(s)) || fell;
    }
    expect(fell, isFalse);
  });

  test('la sensibilidad cambia el umbral', () {
    expect(FallDetector.sensitivity('alta').threshold, lessThan(FallDetector.sensitivity('baja').threshold));
  });
}
