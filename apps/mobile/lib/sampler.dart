// Muestreo adaptativo. Sin plugins: testeable con flutter_test.
//
// Regla de registro: se guarda un punto nuevo solo si, respecto del último
// registrado, se movió ≥ 6 m o subió/bajó ≥ 3 m. Si la precisión del fix es
// peor que el umbral, manda la precisión (el ruido del GPS quieto no genera puntos).
// Regla de muestreo: a mayor velocidad, intervalo más corto.
import 'dart:math';

class Fix {
  const Fix({
    required this.ts,
    required this.lat,
    required this.lon,
    this.alt = 0,
    this.acc = 0,
    this.altAcc = 0,
    this.speed = -1,
    this.heading = -1,
    this.mock = false,
  });

  final DateTime ts;
  final double lat, lon, alt;
  final double acc; // m, horizontal
  final double altAcc; // m, vertical (0 = desconocida)
  final double speed; // m/s (<0 = desconocida)
  final double heading;
  final bool mock;
}

/// Distancia en metros (haversine).
double distanceM(Fix a, Fix b) {
  const r = 6371000.0;
  final dLat = (b.lat - a.lat) * pi / 180, dLon = (b.lon - a.lon) * pi / 180;
  final h = pow(sin(dLat / 2), 2) +
      cos(a.lat * pi / 180) * cos(b.lat * pi / 180) * pow(sin(dLon / 2), 2);
  return 2 * r * asin(min(1, sqrt(h)));
}

class Sampler {
  Sampler({
    this.minMoveM = 6,
    this.minClimbM = 3,
    this.maxAccM = 50,
    this.maxSpeedMps = 70, // ~250 km/h: más que eso entre dos fixes es un salto
  });

  final double minMoveM, minClimbM, maxAccM, maxSpeedMps;

  /// Intervalo de muestreo por velocidad (m/s): [hasta, intervalo].
  static const tiers = <(double, Duration)>[
    (0.5, Duration(seconds: 15)), // quieto: sigue evaluando
    (2, Duration(seconds: 5)), // a pie (≤ 7 km/h)
    (8.4, Duration(seconds: 3)), // ≤ 30 km/h
    (22.3, Duration(seconds: 2)), // ≤ 80 km/h
    (double.infinity, Duration(seconds: 1)),
  ];

  Fix? last; // último registrado
  int _jumps = 0;
  int _tier = 0;
  int _slower = 0;

  Duration get interval => tiers[_tier].$2;

  /// true = registrar este fix.
  bool offer(Fix f) {
    if (f.acc > maxAccM) return false;
    final l = last;
    if (l == null) return _take(f);
    final d = distanceM(l, f);
    final dt = f.ts.difference(l.ts).inMilliseconds / 1000;
    if (dt <= 0) return false;
    if (d / dt > maxSpeedMps && d > f.acc + l.acc) {
      // ponytail: 3 saltos seguidos = el último registrado era el malo; se acepta el nuevo.
      if (++_jumps < 3) return false;
    } else {
      _jumps = 0;
    }
    final moved = d >= max(minMoveM, f.acc);
    final climbed = (f.alt - l.alt).abs() >= max(minClimbM, f.altAcc);
    return moved || climbed ? _take(f) : false;
  }

  bool _take(Fix f) {
    last = f;
    _jumps = 0;
    return true;
  }

  /// Devuelve el nuevo intervalo si cambió. Acelerar aplica ya (no perder
  /// puntos); desacelerar espera 3 fixes seguidos (evita oscilar en semáforos).
  Duration? updateSpeed(double speedMps) {
    var t = tiers.indexWhere((x) => speedMps < x.$1);
    if (t < 0) t = tiers.length - 1;
    if (t > _tier) {
      _tier = t;
      _slower = 0;
      return interval;
    }
    if (t < _tier) {
      if (++_slower >= 3) {
        _tier = t;
        _slower = 0;
        return interval;
      }
    } else {
      _slower = 0;
    }
    return null;
  }

  /// Velocidad útil del fix: la reportada o, si no hay, la estimada contra el último.
  double speedOf(Fix f) {
    if (f.speed >= 0) return f.speed;
    final l = last;
    if (l == null) return 0;
    final dt = f.ts.difference(l.ts).inMilliseconds / 1000;
    return dt > 0 ? distanceM(l, f) / dt : 0;
  }
}
