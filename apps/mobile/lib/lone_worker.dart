// Hombre solo (AV-01) del lado del servicio: pregunta "¿Estás bien?" cuando vence el
// control y detecta caídas con el acelerómetro. Si no hay respuesta, el servidor dispara
// la alarma por su cuenta (lone_worker_sweep); la caída sin confirmar la avisa la app.
import 'dart:async';
import 'dart:math';

import 'package:sensors_plus/sensors_plus.dart';

typedef Call = Future<Object?> Function(String fn, [Map<String, Object?> args]);

/// Caída = golpe por encima del umbral seguido de 30 s de quietud (dentro del minuto).
class FallDetector {
  FallDetector({this.threshold = 24.5});

  /// m/s²: 2 g sensibilidad alta, 2,5 g media, 3 g baja.
  factory FallDetector.sensitivity(String s) =>
      FallDetector(threshold: switch (s) { 'alta' => 19.6, 'baja' => 29.4, _ => 24.5 });

  final double threshold;
  DateTime? _impact;
  DateTime? _stillSince;

  bool add(double x, double y, double z, DateTime t) {
    final g = sqrt(x * x + y * y + z * z);
    if (g > threshold) {
      _impact = t;
      _stillSince = null;
      return false;
    }
    final impact = _impact;
    if (impact == null) return false;
    if (t.difference(impact) > const Duration(seconds: 60)) {
      _impact = null;
      return false;
    }
    if ((g - 9.81).abs() > 1.5) {
      _stillSince = null; // se mueve: está bien
      return false;
    }
    _stillSince ??= t;
    if (t.difference(_stillSince!) >= const Duration(seconds: 30)) {
      _impact = null;
      _stillSince = null;
      return true;
    }
    return false;
  }
}

class LoneWorker {
  LoneWorker(this._call, this._alert);

  final Call _call;
  final void Function(String text) _alert; // abre la app y cambia la notificación

  Map<String, dynamic>? policy;
  DateTime? due;
  String state = 'off'; // off | ok | prompt | fall
  DateTime? fallDeadline;
  double? lat, lon;
  StreamSubscription<AccelerometerEvent>? _sub;

  Future<void> refresh() async {
    final r = await _call('app_lone_worker');
    if (r is! Map) return; // sin red: sigue con lo último
    policy = r.cast<String, dynamic>();
    if (policy!['active'] != true) {
      state = 'off';
      due = null;
      _stopFall();
      return;
    }
    due = DateTime.tryParse(policy!['next_due_at'] as String? ?? '');
    if (state == 'off') state = 'ok';
    if (policy!['fall_detection'] == true) {
      _startFall(policy!['fall_sensitivity'] as String? ?? 'media');
    } else {
      _stopFall();
    }
  }

  Future<void> tick(DateTime now) async {
    final d = due;
    if (state == 'ok' && d != null && !now.isBefore(d)) {
      state = 'prompt';
      _alert('¿Estás bien? Abrí la app y confirmá');
    }
    final f = fallDeadline;
    if (state == 'fall' && f != null && now.isAfter(f)) {
      state = policy?['active'] == true ? 'ok' : 'off';
      fallDeadline = null;
      await _call('app_lone_worker_alarm', {'p_kind': 'fall_detected', 'p_lat': lat, 'p_lon': lon});
    }
  }

  /// "Estoy bien": confirma y reprograma el próximo control.
  Future<void> ok() async {
    state = policy?['active'] == true ? 'ok' : 'off';
    fallDeadline = null;
    final r = await _call('app_lone_worker_checkin', {'p_lat': lat, 'p_lon': lon});
    if (r is Map && r['next_due_at'] is String) due = DateTime.tryParse(r['next_due_at'] as String);
  }

  Future<void> silentPanic() =>
      _call('app_lone_worker_alarm', {'p_kind': 'silent_panic', 'p_lat': lat, 'p_lon': lon});

  void _startFall(String sensitivity) {
    if (_sub != null) return;
    final det = FallDetector.sensitivity(sensitivity);
    _sub = accelerometerEventStream().listen((e) {
      if (det.add(e.x, e.y, e.z, DateTime.now()) && state != 'fall') {
        state = 'fall';
        fallDeadline = DateTime.now().add(const Duration(seconds: 60));
        _alert('¿Te caíste? Abrí la app y confirmá que estás bien');
      }
    });
  }

  void _stopFall() {
    _sub?.cancel();
    _sub = null;
  }

  Map<String, Object?> snapshot() => {
        'active': policy?['active'] == true,
        'policy': policy?['policy'],
        'interval_min': policy?['interval_min'],
        'next_due_at': due?.toIso8601String(),
        'state': state,
        'fall_deadline': fallDeadline?.toIso8601String(),
      };
}
