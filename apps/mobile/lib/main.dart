import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';

import 'collector.dart' show PanicState;
import 'config.dart';
import 'service.dart';
import 'supa.dart';

/// Último estado que publicó el servicio (null = todavía no respondió).
final svc = ValueNotifier<Map<String, dynamic>?>(null);
final svcError = ValueNotifier<String?>(null);

void _send(Map<String, Object?> cmd) => FlutterForegroundTask.sendDataToTask(jsonEncode(cmd));

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  FlutterForegroundTask.initCommunicationPort();
  FlutterForegroundTask.addTaskDataCallback((data) {
    final m = jsonDecode(data as String) as Map<String, dynamic>;
    if (m['error'] != null) {
      svcError.value = m['error'] as String;
    } else {
      svc.value = m;
    }
  });
  initService();
  // El servicio vive siempre (arranca con el equipo); la UI lo muestra y le da órdenes.
  // Android no deja arrancar un servicio de ubicación sin permiso: la primera vez arranca tras el login.
  if (await Permission.locationWhenInUse.isGranted) {
    await ensureService();
    _send({'cmd': 'snapshot'});
  }
  runApp(const AvoirApp());
}

class AvoirApp extends StatelessWidget {
  const AvoirApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Avoir Campo',
      theme: ThemeData(colorSchemeSeed: Colors.indigo),
      home: ValueListenableBuilder<Map<String, dynamic>?>(
        valueListenable: svc,
        builder: (context, s, _) =>
            s?['signed_in'] == true ? const HomePage() : LoginPage(expired: s?['auth_lost'] == true),
      ),
    );
  }
}

/// Consentimiento + permisos. Se piden al ingresar porque el seguimiento lo
/// activa el horario de la empresa, no un botón.
Future<bool> askPermissions(BuildContext context) async {
  if (await Permission.locationAlways.isGranted) return true;
  if (!context.mounted) return false;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Ubicación en horario de trabajo'),
      content: const Text(
        'Durante tu horario laboral (el que define tu empresa), Avoir Campo registra '
        'tu ubicación precisa —también con la app cerrada— y la envía a tu empresa. '
        'Registra un punto cuando te movés más de 6 m o cambiás 3 m de altura, y '
        'muestrea más seguido cuanto más rápido vas. Fuera de horario no registra '
        'ubicación.\n\n'
        'Te vamos a pedir: ubicación precisa, "Permitir todo el tiempo", '
        'notificaciones (para mostrar el estado) y no optimizar la batería de la app.',
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('No acepto')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Acepto')),
      ],
    ),
  );
  if (ok != true) return false;
  if (!(await Permission.locationWhenInUse.request()).isGranted) return false;
  await Permission.notification.request();
  await Permission.locationAlways.request(); // si lo niega, el estado se lo informa a la empresa
  if (!await FlutterForegroundTask.isIgnoringBatteryOptimizations) {
    await FlutterForegroundTask.requestIgnoreBatteryOptimization();
  }
  return true;
}

class LoginPage extends StatefulWidget {
  const LoginPage({super.key, this.expired = false});

  final bool expired;

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _email = TextEditingController();
  final _pass = TextEditingController();
  bool _busy = false;
  String? _error;

  Future<void> _login() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final session = await Supa(supabaseUrl, supabaseKey).password(_email.text.trim(), _pass.text);
      if (!mounted) return;
      if (!await askPermissions(context)) {
        _error = 'Sin permiso de ubicación no se puede usar la app.';
      } else {
        await ensureService();
        // Un servicio recién arrancado publica su primer estado al estar listo.
        if (svc.value == null) {
          final ready = Completer<void>();
          void l() {
            if (!ready.isCompleted) ready.complete();
          }

          svc.addListener(l);
          await ready.future.timeout(const Duration(seconds: 20), onTimeout: () {});
          svc.removeListener(l);
        }
        _send({'cmd': 'login', 'session': session.toJson()});
      }
    } on AuthException catch (e) {
      _error = e.message;
    } on Exception {
      _error = 'Sin conexión. Probá de nuevo.';
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  void dispose() {
    _email.dispose();
    _pass.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Avoir Campo')),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          if (widget.expired)
            const Padding(
              padding: EdgeInsets.only(bottom: 16),
              child: Text('Tu sesión venció. Ingresá de nuevo.', style: TextStyle(color: Colors.red)),
            ),
          TextField(
            controller: _email,
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.email],
            decoration: const InputDecoration(labelText: 'Email'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _pass,
            obscureText: true,
            decoration: const InputDecoration(labelText: 'Contraseña'),
            onSubmitted: (_) => _login(),
          ),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: _busy ? null : _login,
            child: Text(_busy ? 'Ingresando…' : 'Ingresar'),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: Text(_error!, style: const TextStyle(color: Colors.red)),
            ),
        ],
      ),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  @override
  void initState() {
    super.initState();
    svcError.addListener(_onError);
  }

  @override
  void dispose() {
    svcError.removeListener(_onError);
    super.dispose();
  }

  void _onError() {
    final e = svcError.value;
    if (e == null || !mounted) return;
    svcError.value = null;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e)));
  }

  void _panic() {
    unawaited(HapticFeedback.heavyImpact());
    _send({'cmd': 'panic'});
  }

  @override
  Widget build(BuildContext context) {
    final big = Theme.of(context).textTheme.titleLarge;
    return ValueListenableBuilder<Map<String, dynamic>?>(
      valueListenable: svc,
      builder: (context, snap, _) {
        final s = snap ?? const <String, dynamic>{};
        final tracking = s['tracking'] == true;
        final inHours = s['in_hours'] == true;
        final open = s['shift_open'] == true;
        final next = DateTime.tryParse(s['next_change'] as String? ?? '')?.toLocal();
        final last = DateTime.tryParse(s['last_sent'] as String? ?? '')?.toLocal();
        final reg = s['register'] as int? ?? 0;
        final panic = PanicState.values.asNameMap()[s['panic']] ?? PanicState.idle;
        return Scaffold(
          appBar: AppBar(
            title: const Text('Avoir Campo'),
            actions: [
              IconButton(
                tooltip: inHours ? 'En horario de trabajo no se puede salir' : 'Salir',
                icon: const Icon(Icons.logout),
                onPressed: inHours ? null : () => _send({'cmd': 'logout'}),
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.all(24),
            children: [
              Text(tracking ? 'Seguimiento ACTIVO' : (inHours ? 'Seguimiento detenido' : 'Fuera de horario'),
                  style: big?.copyWith(
                      color: tracking ? Colors.green.shade800 : (inHours ? Colors.red : null),
                      fontWeight: FontWeight.bold)),
              Text(
                s['schedule'] == true
                    ? (next == null ? 'Según tu horario laboral' : '${tracking ? 'Hasta' : 'Vuelve'} ${_hhmm(next)}')
                    : 'Sin horario asignado: seguimiento continuo',
              ),
              if (tracking && s['interval_s'] != null) Text('Muestreo: cada ${s['interval_s']} s'),
              const SizedBox(height: 8),
              Text('Último envío: ${last == null ? '—' : _hhmm(last)}', style: big),
              Text('Pendientes: ${s['pending'] ?? 0}', style: big),
              if (reg < 200 || reg >= 300)
                Text('Dispositivo no registrado (${reg == 0 ? 'sin red' : 'HTTP $reg'})',
                    style: const TextStyle(color: Colors.red)),
              const SizedBox(height: 24),
              // Fichaje = asistencia. No prende ni apaga el seguimiento.
              SizedBox(
                height: 64,
                child: FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: open ? Colors.blueGrey : Colors.green.shade700),
                  onPressed: () => _send({'cmd': 'shift', 'start': !open}),
                  child: Text(open ? 'Marcar salida' : 'Marcar entrada', style: const TextStyle(fontSize: 22)),
                ),
              ),
              const SizedBox(height: 40),
              Center(child: PanicButton(onFire: _panic, enabled: panic != PanicState.sending)),
              const SizedBox(height: 12),
              Center(child: Text(_panicText(panic), style: big)),
            ],
          ),
        );
      },
    );
  }
}

String _hhmm(DateTime t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

String _panicText(PanicState s) => switch (s) {
      PanicState.idle => 'Mantené presionado para pánico',
      PanicState.sending => 'Enviando pánico…',
      PanicState.received => 'Pánico recibido',
      PanicState.queued => 'No enviado: reintentando',
    };

/// Botón de pánico: hay que mantenerlo 1,5 s; el anillo muestra el progreso.
class PanicButton extends StatefulWidget {
  const PanicButton({super.key, required this.onFire, required this.enabled});

  final VoidCallback onFire;
  final bool enabled;

  @override
  State<PanicButton> createState() => _PanicButtonState();
}

class _PanicButtonState extends State<PanicButton> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
  )..addStatusListener((s) {
      if (s == AnimationStatus.completed) {
        widget.onFire();
        _c.reset();
      }
    });

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _release() {
    if (_c.isAnimating) _c.reset();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Botón de pánico, mantener presionado',
      child: Listener(
        onPointerDown: widget.enabled ? (_) => _c.forward(from: 0) : null,
        onPointerUp: (_) => _release(),
        onPointerCancel: (_) => _release(),
        child: AnimatedBuilder(
          animation: _c,
          builder: (context, _) => SizedBox(
            width: 200,
            height: 200,
            child: Stack(
              fit: StackFit.expand,
              children: [
                CircularProgressIndicator(
                  value: _c.value,
                  strokeWidth: 12,
                  color: Colors.red.shade900,
                  backgroundColor: Colors.red.shade100,
                ),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: widget.enabled ? Colors.red : Colors.grey,
                    ),
                    child: const Center(
                      child: Text('PÁNICO',
                          style: TextStyle(
                              color: Colors.white, fontSize: 28, fontWeight: FontWeight.bold)),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
