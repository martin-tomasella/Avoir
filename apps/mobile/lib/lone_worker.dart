// Hombre solo (AV-01) del lado del servicio: pregunta "¿Estás bien?" cuando vence el
// control y detecta caídas con el acelerómetro. Si no hay respuesta, el servidor dispara
// la alarma por su cuenta (lone_worker_sweep); la caída sin confirmar la avisa la app.
// Sin señal, lo que hay que avisar queda guardado y se reintenta en cada tick.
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

/// Nivel de aviso en el teléfono: '' nada · 'prompt' pregunta · 'pre' alarma fuerte (la hace sonar AvoirApp.kt).
typedef Alert = void Function(String level, String? text);

class LoneWorker {
  LoneWorker(this._call, this._alert, {List<Map<String, Object?>>? queue, void Function(List<Map<String, Object?>>)? save})
      : _queue = queue ?? [],
        _save = save ?? ((_) {});

  static const preAlarm = Duration(minutes: 2); // sin respuesta: alarma fuerte. A los 5 min avisa el servidor.
  static const fallWait = Duration(seconds: 60);

  final Call _call;
  final Alert _alert;
  final List<Map<String, Object?>> _queue; // avisos que todavía no llegaron al servidor
  final void Function(List<Map<String, Object?>>) _save;

  Map<String, dynamic>? policy;
  DateTime? due;
  String state = 'off'; // off | ok | prompt | pre | fall
  DateTime? fallDeadline;
  double? lat, lon;
  bool _okPending = false;
  bool _flushing = false;
  String? _sensitivity;
  StreamSubscription<AccelerometerEvent>? _sub;

  bool get active => policy?['active'] == true;
  bool get asking => state == 'prompt' || state == 'pre' || state == 'fall';

  Future<void> refresh() async {
    final r = await _call('app_lone_worker');
    if (r is! Map) return; // sin red: sigue con lo último
    policy = r.cast<String, dynamic>();
    if (!active) {
      if (asking) _alert('', null);
      state = 'off';
      due = null;
      _stopFall();
      return;
    }
    // Con un "estoy bien" sin enviar, el vencimiento del servidor es viejo: vale el local.
    if (!_okPending) due = DateTime.tryParse(policy!['next_due_at'] as String? ?? '');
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
      _alert('prompt', '¿Estás bien? Abrí la app y confirmá');
    }
    if (state == 'prompt' && d != null && !now.isBefore(d.add(preAlarm))) {
      state = 'pre';
      _alert('pre', '¿Estás bien? Si no confirmás avisamos a tu supervisor');
    }
    final f = fallDeadline;
    if (state == 'fall' && f != null && now.isAfter(f)) {
      state = active ? 'ok' : 'off';
      fallDeadline = null;
      _alert('', null);
      _enqueue('fall_detected', now);
    }
    await flush();
  }

  /// "Estoy bien": confirma y reprograma el próximo control, haya o no señal.
  Future<void> ok(DateTime now) async {
    state = active ? 'ok' : 'off';
    fallDeadline = null;
    _alert('', null);
    if (!active) return;
    due = now.add(Duration(minutes: (policy!['interval_min'] as num?)?.toInt() ?? 30));
    _okPending = true;
    await flush();
  }

  void fall(DateTime now) {
    if (state == 'fall') return;
    state = 'fall';
    fallDeadline = now.add(fallWait);
    _alert('pre', '¿Te caíste? Abrí la app y confirmá que estás bien');
  }

  Future<void> silentPanic(DateTime now) async {
    _enqueue('silent_panic', now);
    await flush();
  }

  void _enqueue(String kind, DateTime now) {
    _queue.add({'p_kind': kind, 'p_lat': lat, 'p_lon': lon, 'p_ts': now.toUtc().toIso8601String()});
    _save(_queue);
  }

  Future<void> flush() async {
    if (_flushing) return;
    _flushing = true;
    try {
      while (_queue.isNotEmpty) {
        if (await _call('app_lone_worker_alarm', _queue.first) is! Map) break; // sin red: el próximo tick reintenta
        _queue.removeAt(0);
        _save(_queue);
      }
      if (_okPending) {
        final r = await _call('app_lone_worker_checkin', {'p_lat': lat, 'p_lon': lon});
        if (r is Map) {
          _okPending = false;
          due = DateTime.tryParse(r['next_due_at'] as String? ?? '') ?? due;
        }
      }
    } finally {
      _flushing = false;
    }
  }

  void _startFall(String sensitivity) {
    if (_sub != null && _sensitivity == sensitivity) return;
    _stopFall();
    _sensitivity = sensitivity;
    final det = FallDetector.sensitivity(sensitivity);
    // 50 muestras por segundo: un golpe dura decenas de milisegundos; con el ritmo normal (5/s) se pierde.
    _sub = accelerometerEventStream(samplingPeriod: SensorInterval.gameInterval).listen((e) {
      final now = DateTime.now().toUtc();
      if (det.add(e.x, e.y, e.z, now)) fall(now);
    });
  }

  void _stopFall() {
    _sub?.cancel();
    _sub = null;
  }

  Map<String, Object?> snapshot() => {
        'active': active,
        'policy': policy?['policy'],
        'interval_min': policy?['interval_min'],
        'next_due_at': due?.toIso8601String(),
        'state': state,
        'fall_deadline': fallDeadline?.toIso8601String(),
        'pending': _queue.length,
      };
}
