// Jornada: eventos de inicio/fin, posiciones y estado periódico.
import 'dart:async';

import 'package:battery_plus/battery_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'collector.dart';

class Tracker {
  Tracker(this.outbox, this.prefs);

  final Outbox outbox;
  final SharedPreferences prefs;
  final shiftOpen = ValueNotifier<bool>(false);
  Position? lastPos;

  StreamSubscription<Position>? _sub;
  Timer? _statusTimer;

  /// Si el proceso murió con la jornada abierta, retoma el tracking (sin nuevo shift_start).
  Future<void> resume() async {
    if (prefs.getBool('shift_open') ?? false) await _startTracking();
  }

  Future<void> startShift() async {
    lastPos ??= await _lastKnown();
    await outbox.add(_event('shift_start'));
    await prefs.setBool('shift_open', true);
    await _startTracking();
  }

  Future<void> endShift() async {
    await _sub?.cancel();
    _sub = null;
    _statusTimer?.cancel();
    await outbox.add(_event('shift_end'));
    await prefs.setBool('shift_open', false);
    shiftOpen.value = false;
  }

  /// Última posición conocida, para el pánico.
  Future<Position?> bestPosition() async => lastPos ?? await _lastKnown();

  Future<void> _startTracking() async {
    shiftOpen.value = true;
    await _sub?.cancel();
    // ponytail: el servicio en primer plano de geolocator vive mientras viva el
    // engine de la Activity; si el usuario cierra la app desde recientes, el
    // tracking se corta hasta reabrirla (resume()). Pasar a flutter_foreground_task
    // (isolate propio) si el piloto muestra cortes.
    _sub = Geolocator.getPositionStream(
      locationSettings: AndroidSettings(
        accuracy: LocationAccuracy.high,
        intervalDuration: const Duration(seconds: 30),
        foregroundNotificationConfig: const ForegroundNotificationConfig(
          notificationTitle: 'Avoir Campo',
          notificationText: 'Jornada abierta: enviando ubicación',
          notificationChannelName: 'Jornada',
          enableWakeLock: true,
          setOngoing: true,
        ),
      ),
    ).listen(_onPosition, onError: (Object _) {}); // GPS apagado: lo refleja el status
    _statusTimer?.cancel();
    _statusTimer = Timer.periodic(const Duration(minutes: 5), (_) => _status());
    unawaited(_status());
  }

  void _onPosition(Position p) {
    lastPos = p;
    unawaited(outbox.add({
      'kind': 'position',
      'ts': p.timestamp.toUtc().toIso8601String(),
      'lat': p.latitude,
      'lon': p.longitude,
      'speed': p.speed < 0 ? null : p.speed * 3.6, // m/s → km/h (unidad de la DB)
      'heading': p.heading < 0 ? null : p.heading,
      'altitude': p.altitude,
    }));
  }

  Future<void> _status() async {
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
    });
  }

  Msg _event(String type) => {
        'kind': 'event',
        'type': type,
        'ts': nowTs(),
        'lat': ?lastPos?.latitude,
        'lon': ?lastPos?.longitude,
      };

  Future<Position?> _lastKnown() async {
    try {
      return await Geolocator.getLastKnownPosition();
    } on Exception {
      return null;
    }
  }
}
