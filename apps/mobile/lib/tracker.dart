// Seguimiento (corre dentro del servicio en primer plano). El horario decide si
// se sigue; el muestreo lo decide el Sampler. El fichaje es solo asistencia.
import 'dart:async';

import 'package:battery_plus/battery_plus.dart';
import 'package:geolocator/geolocator.dart';

import 'collector.dart';
import 'sampler.dart';

class Tracker {
  Tracker(this.outbox);

  final Outbox outbox;
  final sampler = Sampler();
  bool tracking = false;
  Position? lastPos;

  StreamSubscription<Position>? _sub;
  Duration? _streamInterval;
  bool _gpsError = false;

  Duration? get interval => tracking ? _streamInterval : null;

  /// Enciende/apaga el GPS. Idempotente; deja constancia del motivo.
  Future<void> setActive(bool on, String reason) async {
    if (on == tracking) {
      if (on && (_sub == null || _gpsError)) await _listen(sampler.interval); // reintento tras error
      return;
    }
    tracking = on;
    await outbox.add(_event(on ? 'tracking_on' : 'tracking_off', {'reason': reason}));
    if (on) {
      await _listen(sampler.interval);
    } else {
      await _sub?.cancel();
      _sub = null;
    }
  }

  /// Eventos de jornada (fichaje, pausas, pedidos de ausencia): se informan, no tocan el seguimiento.
  Future<void> event(String type, [Map<String, Object?>? payload]) => outbox.add(_event(type, payload));

  Future<Position?> bestPosition() async {
    if (lastPos != null) return lastPos;
    try {
      return await Geolocator.getLastKnownPosition();
    } on Exception {
      return null;
    }
  }

  Future<void> _listen(Duration interval) async {
    await _sub?.cancel();
    _streamInterval = interval;
    _gpsError = false;
    _sub = Geolocator.getPositionStream(
      locationSettings: AndroidSettings(
        accuracy: LocationAccuracy.best,
        distanceFilter: 0, // el filtro de 6 m / 3 m lo aplica el Sampler
        intervalDuration: interval,
      ),
    ).listen(_onPosition, onError: (Object e) async {
      if (_gpsError) return;
      _gpsError = true;
      await outbox.add(_event('tracking_off', {'reason': 'gps_error', 'detail': '$e'}));
    });
  }

  void _onPosition(Position p) {
    lastPos = p;
    _gpsError = false;
    final f = Fix(
      ts: p.timestamp.toUtc(),
      lat: p.latitude,
      lon: p.longitude,
      alt: p.altitude,
      acc: p.accuracy,
      altAcc: p.altitudeAccuracy,
      speed: p.speed,
      heading: p.heading,
      mock: p.isMocked,
    );
    final speed = sampler.speedOf(f);
    final next = sampler.updateSpeed(speed);
    if (sampler.offer(f)) {
      unawaited(outbox.add({
        'kind': 'position',
        'ts': f.ts.toIso8601String(),
        'lat': f.lat,
        'lon': f.lon,
        'speed': speed * 3.6, // m/s → km/h (unidad de la DB)
        'heading': f.heading < 0 ? null : f.heading,
        'altitude': f.alt,
        'attributes': {'acc': f.acc.round(), if (f.mock) 'mock': true},
      }, flushNow: false));
    }
    if (next != null && next != _streamInterval) unawaited(_listen(next));
  }

  /// Estado del equipo (cada 5 min): lo que el supervisor necesita para saber si el seguimiento es confiable.
  Future<void> status({required bool scheduleAssigned}) async {
    int? battery;
    try {
      battery = await Battery().batteryLevel;
    } on Exception {
      battery = null;
    }
    await outbox.add({
      'kind': 'status',
      'ts': nowTs(),
      'battery': ?battery,
      'gps': await Geolocator.isLocationServiceEnabled(),
      'permissions': (await Geolocator.checkPermission()).name,
      'tracking': tracking,
      'schedule': scheduleAssigned,
      'interval_s': interval?.inSeconds,
      'app': 'v2',
    });
  }

  Msg _event(String type, [Map<String, Object?>? payload]) => {
        'kind': 'event',
        'type': type,
        'ts': nowTs(),
        'lat': ?lastPos?.latitude,
        'lon': ?lastPos?.longitude,
        'payload': ?payload,
      };
}
