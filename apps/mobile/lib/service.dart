// Servicio en primer plano: dueño de la sesión, la cola y el GPS. Arranca solo
// con el equipo y decide el seguimiento por horario, sin depender del fichaje.
// La UI le habla con sendDataToTask y recibe snapshots con sendDataToMain.
import 'dart:async';
import 'dart:convert';

import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ble_scan.dart';
import 'collector.dart';
import 'config.dart';
import 'lone_worker.dart';
import 'schedule.dart';
import 'sqlite_store.dart';
import 'supa.dart';
import 'tracker.dart';

const _tickMs = 10000; // flush de posiciones y chequeo de horario

void initService() => FlutterForegroundTask.init(
      androidNotificationOptions: AndroidNotificationOptions(
        channelId: 'seguimiento',
        channelName: 'Seguimiento',
        channelDescription: 'Estado del seguimiento de ubicación',
        onlyAlertOnce: true,
      ),
      iosNotificationOptions: const IOSNotificationOptions(),
      foregroundTaskOptions: ForegroundTaskOptions(
        eventAction: ForegroundTaskEventAction.repeat(_tickMs),
        autoRunOnBoot: true,
        autoRunOnMyPackageReplaced: true,
        allowWakeLock: true,
        allowWifiLock: true,
      ),
    );

Future<void> ensureService() async {
  if (await FlutterForegroundTask.isRunningService) return;
  await FlutterForegroundTask.startService(
    serviceId: 701,
    serviceTypes: [ForegroundServiceTypes.location],
    notificationTitle: 'Avoir Campo',
    notificationText: 'Iniciando…',
    callback: startCallback,
  );
}

@pragma('vm:entry-point')
void startCallback() => FlutterForegroundTask.setTaskHandler(AvoirTask());

class AvoirTask extends TaskHandler {
  late SharedPreferences _prefs;
  late Supa _supa;
  late CollectorApi _api;
  late Outbox _outbox;
  late Tracker _tracker;
  late PanicSender _panic;
  late LoneWorker _lone;
  late BleScanner _ble;

  Session? _session;
  bool _authLost = false;
  Schedule _schedule = Schedule.none;
  int _registerStatus = 0;
  int _ticks = 0;
  bool _ready = false;
  String? _notified;

  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {
    _prefs = await SharedPreferences.getInstance();
    final s = _prefs.getString('session');
    _session = s == null ? null : Session.fromJson(jsonDecode(s) as Map<String, dynamic>);
    final sch = _prefs.getString('schedule');
    if (sch != null) _schedule = Schedule.fromJson(jsonDecode(sch) as Map<String, dynamic>);

    var install = _prefs.getString('install_id');
    if (install == null) {
      install = uuidV4();
      await _prefs.setString('install_id', install);
    }
    _supa = Supa(supabaseUrl, supabaseKey);
    _api = CollectorApi(baseUrl: collectorUrl, installId: install, token: _token);
    _outbox = Outbox(await SqliteStore.open(), _api);
    await _outbox.init();
    _tracker = Tracker(_outbox);
    _panic = PanicSender(_api, _outbox);
    _panic.state.addListener(_push);
    await _prefs.setString('lone_alert', ''); // si el proceso murió sonando, arranca en silencio
    _lone = LoneWorker(_call, (level, text) {
      unawaited(_prefs.setString('lone_alert', level)); // AvoirApp.kt lo escucha: sonido y vibración
      if (text == null) {
        _notified = null; // vuelve el texto de seguimiento
      } else {
        unawaited(FlutterForegroundTask.updateService(notificationText: text));
        FlutterForegroundTask.wakeUpScreen();
        FlutterForegroundTask.launchApp();
      }
      _push();
    },
        queue: (jsonDecode(_prefs.getString('lone_queue') ?? '[]') as List).cast<Map<String, Object?>>(),
        save: (q) => unawaited(_prefs.setString('lone_queue', jsonEncode(q))));
    _ble = BleScanner(_call);
    _outbox.pending.addListener(_push);
    _ready = true;

    if (_session != null) await _online();
    await _evaluate();
  }

  @override
  void onRepeatEvent(DateTime timestamp) => unawaited(_tick());

  Future<void> _tick() async {
    if (!_ready) return;
    _ticks++;
    if (_session != null) {
      if (_ticks % 30 == 0) await _tracker.status(scheduleAssigned: _schedule.assigned); // 5 min
      if (_ticks % 360 == 0) await _refreshSchedule(); // 1 h
      if (_ticks % 30 == 0) await _lone.refresh(); // 5 min
      if (_ticks % 30 == 15 && _schedule.active(DateTime.now().toUtc())) {
        unawaited(_ble.scan(lat: _tracker.lastPos?.latitude, lon: _tracker.lastPos?.longitude));
      }
      _lone
        ..lat = _tracker.lastPos?.latitude
        ..lon = _tracker.lastPos?.longitude;
      final before = _lone.state;
      await _powerButton();
      await _lone.tick(DateTime.now().toUtc());
      if (before != _lone.state) _push();
      if (_ticks % 3 == 0) await _flushForms(); // 30 s
      unawaited(_outbox.flush());
    }
    await _evaluate();
  }

  /// Pánico discreto: AvoirApp.kt anota tres pulsaciones seguidas del botón de encendido.
  /// Vale solo con hombre solo activo, para no disparar por jugar con la pantalla.
  Future<void> _powerButton() async {
    await _prefs.reload();
    final at = _prefs.getInt('power_panic_at');
    if (at == null) return;
    await _prefs.remove('power_panic_at');
    final t = DateTime.fromMillisecondsSinceEpoch(at, isUtc: true);
    if (_lone.active && DateTime.now().toUtc().difference(t) < const Duration(minutes: 5)) await _lone.silentPanic(t);
  }

  // ── Formularios offline: se guardan y se reintentan; client_id hace el envío idempotente.
  List<Map<String, dynamic>> get _forms =>
      (jsonDecode(_prefs.getString('forms') ?? '[]') as List).cast<Map<String, dynamic>>();

  Future<void> _saveForms(List<Map<String, dynamic>> f) =>
      _prefs.setString('forms', jsonEncode(f.length > 50 ? f.sublist(f.length - 50) : f));

  Future<void> _flushForms() async {
    final all = _forms;
    if (!all.any((f) => f['sent'] != true)) return;
    final t = await _token();
    if (t == null) return;
    var changed = false;
    for (final f in all.where((f) => f['sent'] != true)) {
      final r = await _supa.rpc('app_submit_form', t, {
        'p_client_id': f['client_id'],
        'p_template': f['template_id'],
        'p_data': f['data'],
        'p_ts': f['ts'],
        'p_lat': f['lat'],
        'p_lon': f['lon'],
        'p_task': f['task_id'],
      });
      if (r == null) break; // sin red: el resto espera
      f['sent'] = true;
      changed = true;
    }
    if (changed) {
      await _saveForms(all);
      _push();
    }
  }

  @override
  void onReceiveData(Object data) => unawaited(_command(jsonDecode(data as String) as Map<String, dynamic>));

  Future<void> _command(Map<String, dynamic> c) async {
    if (!_ready) return;
    switch (c['cmd']) {
      case 'login':
        _session = Session.fromJson(c['session'] as Map<String, dynamic>);
        _authLost = false;
        await _outbox.store.forgetSent();
        await _prefs.setString('session', jsonEncode(_session!.toJson()));
        await _online();
        await _evaluate();
      case 'logout':
        if (_session != null && _schedule.active(DateTime.now().toUtc())) {
          FlutterForegroundTask.sendDataToMain(jsonEncode({'error': 'En horario de trabajo no se puede cerrar sesión.'}));
          break;
        }
        await _tracker.setActive(false, 'logout');
        await _outbox.flush();
        final s = _session;
        _session = null;
        await _prefs.remove('session');
        if (s != null) await _supa.logout(s.access);
        await _evaluate();
      case 'shift':
        final start = c['start'] == true;
        await _prefs.setBool('shift_open', start);
        if (start) {
          await _prefs.setString('shift_since', DateTime.now().toUtc().toIso8601String());
        } else {
          await _prefs.remove('shift_since');
          await _prefs.remove('pause');
        }
        await _tracker.event(start ? 'shift_start' : 'shift_end');
      case 'pause':
        // La pausa se informa; el seguimiento sigue (la regla no la decide el empleado).
        final reason = c['reason'] as String?;
        if (reason == null) {
          await _prefs.remove('pause');
          await _tracker.event('pause_end');
        } else {
          await _prefs.setString('pause', jsonEncode({'reason': reason, 'since': DateTime.now().toUtc().toIso8601String()}));
          await _tracker.event('pause_start', {'reason': reason});
        }
      case 'absence':
        // Pedido de ausencia: la empresa lo aprueba cargando la excepción en la web.
        await _tracker.event('absence_request', {
          'reason': c['reason'],
          'from': c['from'],
          'to': c['to'],
          if ((c['note'] as String?)?.isNotEmpty ?? false) 'note': c['note'],
        });
      case 'form':
        final p = await _tracker.bestPosition();
        await _saveForms([
          ..._forms,
          {
            'client_id': uuidV4(),
            'template_id': c['template_id'],
            'name': c['name'],
            'task_id': c['task_id'],
            'data': c['data'],
            'ts': DateTime.now().toUtc().toIso8601String(),
            'lat': p?.latitude,
            'lon': p?.longitude,
            'sent': false,
          },
        ]);
        _push();
        await _flushForms();
      case 'rpc':
        // La UI no tiene sesión propia: el servicio hace la llamada con su token.
        final t = await _token();
        final r = t == null
            ? null
            : await _supa.rpc(c['fn'] as String, t, (c['args'] as Map?)?.cast<String, Object?>() ?? const {});
        FlutterForegroundTask.sendDataToMain(jsonEncode({'rpc_id': c['id'], 'result': r}));
        return;
      case 'lone_ok':
        await _lone.ok(DateTime.now().toUtc());
        await _evaluate();
      case 'silent_panic':
        await _lone.silentPanic(DateTime.now().toUtc());
      case 'panic':
        final p = await _tracker.bestPosition();
        await _panic.send(lat: p?.latitude, lon: p?.longitude);
    }
    _push();
  }

  /// Con sesión: registrar el equipo y bajar el horario.
  Future<void> _online() async {
    _registerStatus = await _api.register();
    await _refreshSchedule();
    await _lone.refresh();
    await _tracker.status(scheduleAssigned: _schedule.assigned);
    unawaited(_outbox.flush());
  }

  Future<void> _refreshSchedule() async {
    final t = await _token();
    if (t == null) return;
    final r = await _supa.rpc('app_my_schedule', t);
    // ponytail: si la RPC no existe o falla se conserva el último horario (o "siempre").
    if (r is Map<String, dynamic>) {
      _schedule = Schedule.fromJson({...r, 'fetched_at': DateTime.now().toUtc().toIso8601String()});
      await _prefs.setString('schedule', jsonEncode(_schedule.toJson()));
    }
  }

  /// La única regla: con sesión, en horario y con permiso → se sigue.
  Future<void> _evaluate() async {
    final now = DateTime.now().toUtc();
    final inHours = _schedule.active(now);
    final perm = await Geolocator.checkPermission();
    final permOk = perm == LocationPermission.always || perm == LocationPermission.whileInUse;
    final on = _session != null && inHours && permOk;
    final reason = _session == null ? 'logout' : !permOk ? 'no_permission' : 'schedule';
    await _tracker.setActive(on, reason);

    final next = _schedule.nextChange(now);
    final text = _session == null
        ? (_authLost ? 'Sesión vencida: abrí la app para ingresar' : 'Sin sesión')
        : !permOk
            ? 'Sin permiso de ubicación: abrí la app'
            : on
                ? 'En horario: siguiendo tu ubicación${next == null ? '' : ' hasta ${_hhmm(next.toLocal())}'}'
                : 'Fuera de horario: sin seguimiento${next == null ? '' : ' (vuelve ${_hhmm(next.toLocal())})'}';
    if (text != _notified && !_lone.asking) {
      _notified = text;
      unawaited(FlutterForegroundTask.updateService(notificationText: text));
    }
    _push();
  }

  /// RPC con la sesión del servicio (null sin sesión o sin red).
  Future<Object?> _call(String fn, [Map<String, Object?> args = const {}]) async {
    final t = await _token();
    return t == null ? null : _supa.rpc(fn, t, args);
  }

  Future<String?> _token() async {
    final s = _session;
    if (s == null) return null;
    if (!s.stale) return s.access;
    // Un solo refresh a la vez: dos con el mismo refresh token pueden revocar la sesión.
    return _refreshing ??= _refresh(s).whenComplete(() => _refreshing = null);
  }

  Future<String?>? _refreshing;

  Future<String?> _refresh(Session s) async {
    try {
      final n = await _supa.refresh(s.refresh);
      if (n == null) {
        // refresh revocado: hay que volver a ingresar; la cola espera.
        _session = null;
        _authLost = true;
        await _prefs.remove('session');
        unawaited(_evaluate());
        return null;
      }
      _session = n;
      await _prefs.setString('session', jsonEncode(n.toJson()));
      return n.access;
    } on Exception {
      return s.access; // sin red: va el token viejo; el colector responde 401 y la cola reintenta
    }
  }

  void _push() {
    if (!_ready) return;
    final now = DateTime.now().toUtc();
    FlutterForegroundTask.sendDataToMain(jsonEncode({
      'signed_in': _session != null,
      'auth_lost': _authLost,
      'email': _session?.email,
      'tracking': _tracker.tracking,
      'me': _tracker.lastPos == null ? null : {'lat': _tracker.lastPos!.latitude, 'lon': _tracker.lastPos!.longitude},
      'in_hours': _schedule.active(now),
      'schedule': _schedule.assigned,
      'windows': _schedule.toJson()['windows'],
      'shift_open': _prefs.getBool('shift_open') ?? false,
      'shift_since': _prefs.getString('shift_since'),
      'pause': _prefs.getString('pause') == null ? null : jsonDecode(_prefs.getString('pause')!),
      'forms': [for (final f in _forms.reversed) {'name': f['name'], 'ts': f['ts'], 'sent': f['sent']}],
      'pending': _outbox.pending.value,
      'last_sent': _outbox.lastSent.value?.toIso8601String(),
      'register': _registerStatus,
      'install': _prefs.getString('install_id'),
      'panic': _panic.state.value.name,
      'lone': _lone.snapshot(),
    }));
  }

  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async {
    if (!_ready) return;
    // ponytail: si Android mata el servicio sin onDestroy, el hueco se ve en el
    // recorrido y en last_report_at; autoRunOnBoot lo levanta tras reiniciar.
    await _tracker.setActive(false, 'service_stopped');
    await _outbox.flush();
  }
}

String _hhmm(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
