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

  group('control temporizado', () {
    late List<String> alerts;
    late List<(String, Map<String, Object?>)> calls;
    late bool online;
    late LoneWorker w;
    var saved = 0;

    setUp(() async {
      alerts = [];
      calls = [];
      online = true;
      saved = 0;
      w = LoneWorker((fn, [args = const {}]) async {
        if (!online) return null;
        calls.add((fn, args));
        return switch (fn) {
          'app_lone_worker' => {'active': true, 'interval_min': 15, 'next_due_at': at(900).toIso8601String()},
          'app_lone_worker_checkin' => {'next_due_at': at(2000).toIso8601String()},
          _ => {'ok': true},
        };
      }, (level, _) => alerts.add(level), save: (_) => saved++);
      await w.refresh();
      calls.clear();
    });

    test('pregunta al vencer, alarma fuerte a los 2 min y "estoy bien" la corta', () async {
      await w.tick(at(890));
      expect(w.state, 'ok');
      await w.tick(at(900));
      expect(w.state, 'prompt');
      await w.tick(at(1010));
      expect(w.state, 'prompt');
      await w.tick(at(1020));
      expect(w.state, 'pre');
      await w.ok(at(1025));
      expect(alerts, ['prompt', 'pre', '']);
      expect(w.state, 'ok');
      expect(w.due, at(2000)); // el que dio el servidor
    });

    test('"estoy bien" sin señal no vuelve a preguntar y se envía al volver', () async {
      await w.tick(at(900));
      online = false;
      await w.ok(at(910));
      await w.tick(at(920));
      expect(w.state, 'ok');
      expect(w.due, at(910 + 900));
      online = true;
      await w.tick(at(930));
      expect(calls.single.$1, 'app_lone_worker_checkin');
    });

    test('caída sin respuesta y sin señal: se guarda, se reintenta una vez y con su hora', () async {
      online = false;
      w.fall(at(100));
      await w.tick(at(159));
      expect(w.state, 'fall');
      await w.tick(at(161));
      expect(w.state, 'ok');
      expect(w.snapshot()['pending'], 1);
      expect(saved, 1);
      online = true;
      await w.tick(at(400));
      await w.tick(at(410));
      final sent = calls.where((c) => c.$1 == 'app_lone_worker_alarm').toList();
      expect(sent.length, 1);
      expect(sent.single.$2['p_ts'], at(161).toUtc().toIso8601String());
      expect(w.snapshot()['pending'], 0);
    });

    test('responder a una caída la cancela sin alarma', () async {
      w.fall(at(100));
      await w.ok(at(120));
      await w.tick(at(200));
      expect(calls.any((c) => c.$1 == 'app_lone_worker_alarm'), isFalse);
    });

    test('el pánico silencioso no cambia nada en el teléfono', () async {
      await w.silentPanic(at(10));
      expect(alerts, isEmpty);
      expect(calls.single.$2['p_kind'], 'silent_panic');
    });
  });
}
