// Beacons BLE (AV-05): cada 5 min en horario, escanea 10 s y reporta los tags de la
// empresa que tiene cerca (herramientas, contenedores). Corre en el servicio.
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

typedef Call = Future<Object?> Function(String fn, [Map<String, Object?> args]);

class BleScanner {
  BleScanner(this._call);

  final Call _call;
  Set<String> _tags = {};
  DateTime? _tagsAt;

  Future<void> scan({double? lat, double? lon}) async {
    final now = DateTime.now();
    if (_tagsAt == null || now.difference(_tagsAt!) > const Duration(hours: 1)) {
      final r = await _call('app_ble_tags');
      if (r is List) {
        _tags = {for (final t in r) t.toString().toUpperCase()};
        _tagsAt = now;
      }
    }
    if (_tags.isEmpty) return;
    try {
      if (!await FlutterBluePlus.isSupported) return;
      if (FlutterBluePlus.adapterStateNow != BluetoothAdapterState.on) return;
      final seen = <String, int>{};
      final sub = FlutterBluePlus.onScanResults.listen((rs) {
        for (final r in rs) {
          final id = r.device.remoteId.str.toUpperCase();
          if (_tags.contains(id)) seen[id] = r.rssi;
        }
      });
      await FlutterBluePlus.startScan(timeout: const Duration(seconds: 10));
      await FlutterBluePlus.isScanning.where((s) => !s).first;
      await sub.cancel();
      if (seen.isEmpty) return;
      final ts = DateTime.now().toUtc().toIso8601String();
      await _call('app_ble_report', {
        'p_rows': [
          for (final e in seen.entries)
            {'uid': e.key, 'rssi': e.value, 'ts': ts, if (lat != null) 'lat': lat, if (lon != null) 'lon': lon},
        ],
      });
    } on Exception {
      // sin permiso de Bluetooth o adaptador ocupado: se reintenta en la próxima vuelta
    }
  }
}
