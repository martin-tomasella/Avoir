import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'collector.dart';
import 'sqlite_store.dart';
import 'tracker.dart';

const supabaseUrl = String.fromEnvironment(
  'SUPABASE_URL',
  defaultValue: 'https://ohmovnyeypeppswqxzhx.supabase.co',
);
// Clave publishable (pública por diseño; la protección es RLS).
const supabaseKey = String.fromEnvironment(
  'SUPABASE_ANON_KEY',
  defaultValue: 'sb_publishable_9U71UpqT8_-ZAUTSJ8o_Gw_S1vFhxDb',
);
const collectorUrl = String.fromEnvironment(
  'COLLECTOR_URL',
  defaultValue: 'https://auxiliares007-avoir-colector.z8ixjp.easypanel.host',
);
// ponytail: sin certificate pinning en el piloto; agregarlo (SecurityContext con
// el CA/hash del colector) antes de producción.

late final CollectorApi api;
late final Outbox outbox;
late final Tracker tracker;
late final PanicSender panic;

GoTrueClient get auth => Supabase.instance.client.auth;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Supabase.initialize(url: supabaseUrl, publishableKey: supabaseKey);
  final prefs = await SharedPreferences.getInstance();
  var install = prefs.getString('install_id');
  if (install == null) {
    install = uuidV4();
    await prefs.setString('install_id', install);
  }
  api = CollectorApi(baseUrl: collectorUrl, installId: install, token: _token);
  outbox = Outbox(await SqliteStore.open(), api);
  await outbox.init();
  tracker = Tracker(outbox, prefs);
  panic = PanicSender(api, outbox);
  if (auth.currentSession != null) await tracker.resume();
  runApp(const AvoirApp());
}

Future<String?> _token() async {
  var s = auth.currentSession;
  if (s != null && s.isExpired) {
    try {
      s = (await auth.refreshSession()).session ?? s;
    } on Exception {
      // sin red: va el token viejo, el colector responde 401 y la cola reintenta
    }
  }
  return s?.accessToken;
}

class AvoirApp extends StatelessWidget {
  const AvoirApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Avoir Campo',
      theme: ThemeData(colorSchemeSeed: Colors.indigo),
      home: StreamBuilder<AuthState>(
        stream: auth.onAuthStateChange,
        builder: (context, _) =>
            auth.currentSession == null ? const LoginPage() : const HomePage(),
      ),
    );
  }
}

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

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
      await auth.signInWithPassword(email: _email.text.trim(), password: _pass.text);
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
  int? _registerStatus;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _register();
  }

  Future<void> _register() async {
    final s = await api.register();
    if (mounted) setState(() => _registerStatus = s);
    unawaited(outbox.flush());
  }

  /// Consentimiento + permisos, pedidos en el momento de usarlos.
  Future<bool> _askPermissions() async {
    if (await Permission.locationAlways.isGranted) return true;
    if (!mounted) return false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Ubicación durante la jornada'),
        content: const Text(
          'Mientras tu jornada esté abierta, Avoir Campo registra tu ubicación '
          'precisa cada 30 segundos, también con la app en segundo plano, y la '
          'envía a tu empresa. Al terminar la jornada deja de registrarla.\n\n'
          'Te vamos a pedir: ubicación precisa, ubicación "Permitir todo el '
          'tiempo" y notificaciones (para mostrar que la jornada está activa).',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('No acepto')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Acepto')),
        ],
      ),
    );
    if (ok != true) return false;
    if (!(await Permission.locationWhenInUse.request()).isGranted) {
      _snack('Sin permiso de ubicación no se puede abrir la jornada.');
      return false;
    }
    await Permission.notification.request();
    if (!(await Permission.locationAlways.request()).isGranted) {
      _snack('Sin "Permitir todo el tiempo" la ubicación puede cortarse en segundo plano.');
    }
    return true;
  }

  Future<void> _toggleShift() async {
    setState(() => _busy = true);
    if (tracker.shiftOpen.value) {
      await tracker.endShift();
    } else if (await _askPermissions()) {
      await tracker.startShift();
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _panic() async {
    unawaited(HapticFeedback.heavyImpact());
    final p = await tracker.bestPosition();
    await panic.send(lat: p?.latitude, lon: p?.longitude);
  }

  void _snack(String text) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) {
    final big = Theme.of(context).textTheme.titleLarge;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Avoir Campo'),
        actions: [
          ValueListenableBuilder<bool>(
            valueListenable: tracker.shiftOpen,
            builder: (context, open, _) => IconButton(
              tooltip: open ? 'Terminá la jornada para salir' : 'Salir',
              icon: const Icon(Icons.logout),
              onPressed: open ? null : () => auth.signOut(),
            ),
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: Listenable.merge(
          [tracker.shiftOpen, outbox.pending, outbox.lastSent, panic.state],
        ),
        builder: (context, _) {
          final open = tracker.shiftOpen.value;
          final last = outbox.lastSent.value;
          return ListView(
            padding: const EdgeInsets.all(24),
            children: [
              Text(open ? 'Jornada ABIERTA' : 'Jornada cerrada',
                  style: big?.copyWith(
                      color: open ? Colors.green.shade800 : null, fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              Text('Último envío: ${last == null ? '—' : _hhmm(last)}', style: big),
              Text('Pendientes: ${outbox.pending.value}', style: big),
              if (_registerStatus != null && (_registerStatus! < 200 || _registerStatus! >= 300))
                Text('Dispositivo no registrado (${_registerStatus == 0 ? 'sin red' : 'HTTP $_registerStatus'})',
                    style: const TextStyle(color: Colors.red)),
              const SizedBox(height: 24),
              SizedBox(
                height: 72,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                      backgroundColor: open ? Colors.blueGrey : Colors.green.shade700),
                  onPressed: _busy ? null : _toggleShift,
                  child: Text(open ? 'Terminar jornada' : 'Iniciar jornada',
                      style: const TextStyle(fontSize: 22)),
                ),
              ),
              const SizedBox(height: 40),
              Center(child: PanicButton(onFire: _panic, enabled: panic.state.value != PanicState.sending)),
              const SizedBox(height: 12),
              Center(child: Text(_panicText(panic.state.value), style: big)),
            ],
          );
        },
      ),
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
