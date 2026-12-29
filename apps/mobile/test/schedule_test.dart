import 'package:avoir_campo/schedule.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final fetched = DateTime.utc(2026, 12, 7, 10);
  // Lunes 09–18 ART = 12–21 UTC; martes feriado (sin ventana); miércoles 09–13 y 14–18.
  final s = Schedule.fromJson({
    'assigned': true,
    'windows': [
      ['2026-12-07T12:00:00+00:00', '2026-12-07T21:00:00+00:00'],
      ['2026-12-09T12:00:00+00:00', '2026-12-09T16:00:00+00:00'],
      ['2026-12-09T17:00:00+00:00', '2026-12-09T21:00:00+00:00'],
    ],
    'fetched_at': fetched.toIso8601String(),
  });

  test('sigue solo dentro de las ventanas (horario partido y feriado incluidos)', () {
    expect(s.active(DateTime.utc(2026, 12, 7, 11, 59)), isFalse);
    expect(s.active(DateTime.utc(2026, 12, 7, 12)), isTrue);
    expect(s.active(DateTime.utc(2026, 12, 7, 21)), isFalse); // fin excluido
    expect(s.active(DateTime.utc(2026, 12, 8, 15)), isFalse); // feriado
    expect(s.active(DateTime.utc(2026, 12, 9, 16, 30)), isFalse); // almuerzo
    expect(s.active(DateTime.utc(2026, 12, 9, 17, 30)), isTrue);
  });

  test('sin horario asignado sigue siempre; sin datos frescos (>7 días) también', () {
    expect(Schedule.none.active(DateTime.utc(2026, 12, 7, 3)), isTrue);
    expect(s.active(fetched.add(const Duration(days: 8))), isTrue);
  });

  test('próximo cambio para la UI', () {
    expect(s.nextChange(DateTime.utc(2026, 12, 7, 15)), DateTime.utc(2026, 12, 7, 21));
    expect(s.nextChange(DateTime.utc(2026, 12, 7, 22)), DateTime.utc(2026, 12, 9, 12));
    expect(Schedule.none.nextChange(DateTime.utc(2026, 12, 7)), isNull);
  });

  test('ida y vuelta por JSON (caché del servicio)', () {
    final r = Schedule.fromJson(s.toJson());
    expect(r.windows, s.windows);
    expect(r.fetchedAt, fetched);
    expect(r.assigned, isTrue);
  });
}
