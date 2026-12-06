import 'package:avoir_campo/sampler.dart';
import 'package:flutter_test/flutter_test.dart';

final t0 = DateTime.utc(2026, 12, 7, 12);
const lat0 = -34.6037, lon0 = -58.3816;
const mPerDegLat = 111320.0;

/// Fix a `north` metros al norte del origen, `s` segundos después de t0.
Fix fix(double north, int s, {double alt = 20, double acc = 4, double altAcc = 2, double speed = -1}) => Fix(
      ts: t0.add(Duration(seconds: s)),
      lat: lat0 + north / mPerDegLat,
      lon: lon0,
      alt: alt,
      acc: acc,
      altAcc: altAcc,
      speed: speed,
    );

void main() {
  test('registra el primero y luego solo si se movió ≥ 6 m', () {
    final s = Sampler();
    expect(s.offer(fix(0, 0)), isTrue);
    expect(s.offer(fix(4, 5)), isFalse); // 4 m
    expect(s.offer(fix(5.9, 10)), isFalse); // 5,9 m del registrado
    expect(s.offer(fix(6.5, 15)), isTrue); // 6,5 m
    expect(s.offer(fix(10, 20)), isFalse); // 3,5 m del último registrado
  });

  test('registra si la altura cambia ≥ 3 m aunque no se mueva', () {
    final s = Sampler();
    s.offer(fix(0, 0, alt: 20));
    expect(s.offer(fix(1, 5, alt: 22)), isFalse);
    expect(s.offer(fix(1, 10, alt: 23.2)), isTrue); // subió 3,2 m (piso de arriba)
    expect(s.offer(fix(1, 15, alt: 20)), isTrue); // bajó 3,2 m
  });

  test('con mala precisión el umbral es la precisión: el GPS quieto no genera puntos', () {
    final s = Sampler();
    s.offer(fix(0, 0));
    expect(s.offer(fix(9, 15, acc: 12)), isFalse); // 9 m de "movimiento" con ±12 m
    expect(s.offer(fix(0, 30, alt: 25, altAcc: 8)), isFalse); // 5 m de altura con ±8 m
    expect(s.offer(fix(0, 45, acc: 80)), isFalse); // precisión inutilizable
  });

  test('descarta saltos imposibles, pero acepta si se repiten (el malo era el anterior)', () {
    final s = Sampler();
    s.offer(fix(0, 0));
    expect(s.offer(fix(5000, 1)), isFalse); // 5 km en 1 s
    expect(s.offer(fix(5000, 2)), isFalse);
    expect(s.offer(fix(5000, 3)), isTrue); // tercer fix consistente
    expect(s.offer(fix(5010, 4)), isTrue); // sigue normal desde ahí
  });

  test('a mayor velocidad, menor intervalo; frenar espera 3 fixes', () {
    final s = Sampler();
    expect(s.interval, const Duration(seconds: 15)); // quieto
    expect(s.updateSpeed(1.2), const Duration(seconds: 5)); // a pie
    expect(s.updateSpeed(12), const Duration(seconds: 2)); // 43 km/h, acelera ya
    expect(s.updateSpeed(30), const Duration(seconds: 1)); // 108 km/h
    expect(s.updateSpeed(30), isNull); // sin cambio
    expect(s.updateSpeed(0), isNull); // semáforo: 1
    expect(s.updateSpeed(0), isNull); // 2
    expect(s.updateSpeed(25), isNull); // arrancó: se cuenta de nuevo
    expect(s.updateSpeed(0), isNull);
    expect(s.updateSpeed(0), isNull);
    expect(s.updateSpeed(0), const Duration(seconds: 15)); // 3 seguidos: quieto
  });

  test('sin velocidad reportada la estima contra el último registrado', () {
    final s = Sampler();
    s.offer(fix(0, 0));
    expect(s.speedOf(fix(20, 2)), closeTo(10, 0.1));
    expect(s.speedOf(fix(20, 2, speed: 3)), 3);
  });

  test('recorrido simulado: quieto → ciudad → ruta', () {
    final s = Sampler();
    var pos = 0.0, sec = 0, recorded = 0;
    void drive(double mps, int seconds) {
      final end = sec + seconds;
      while (sec < end) {
        final f = fix(pos, sec, speed: mps);
        final next = s.updateSpeed(s.speedOf(f));
        if (s.offer(f)) recorded++;
        final step = (next ?? s.interval).inSeconds;
        sec += step;
        pos += mps * step;
      }
    }

    drive(0, 120); // quieto 2 min
    final quieto = recorded;
    drive(8, 120); // 29 km/h, 960 m
    final ciudad = recorded - quieto;
    drive(25, 120); // 90 km/h, 3 km
    final ruta = recorded - quieto - ciudad;
    expect(quieto, 1); // solo el primer fix
    expect(ciudad, greaterThanOrEqualTo(35)); // cada 3 s ≈ 24 m
    expect(ruta, greaterThanOrEqualTo(110)); // cada 1 s ≈ 25 m: más muestras a más velocidad
  });
}
