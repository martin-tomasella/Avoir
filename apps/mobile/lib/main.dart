import 'dart:async';

import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';

import 'bridge.dart';
import 'config.dart';
import 'screens/forms.dart';
import 'screens/home.dart';
import 'screens/map.dart';
import 'screens/more.dart';
import 'screens/tasks.dart';
import 'service.dart';
import 'supa.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  FlutterForegroundTask.initCommunicationPort();
  FlutterForegroundTask.addTaskDataCallback(onTaskData);
  initService();
  // El servicio vive siempre (arranca con el equipo); la UI lo muestra y le da órdenes.
  // Android no deja arrancar un servicio de ubicación sin permiso: la primera vez arranca tras el login.
  if (await Permission.locationWhenInUse.isGranted) {
    await ensureService();
    send({'cmd': 'snapshot'});
  }
  runApp(const AvoirApp());
}

class AvoirApp extends StatelessWidget {
  const AvoirApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Avoir Campo',
      debugShowCheckedModeBanner: false,
      theme: avoirTheme(),
      home: ValueListenableBuilder<Map<String, dynamic>?>(
        valueListenable: svc,
        builder: (context, s, _) =>
            s?['signed_in'] == true ? const Shell() : LoginPage(expired: s?['auth_lost'] == true),
      ),
    );
  }
}

class Shell extends StatefulWidget {
  const Shell({super.key});

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int _tab = 0;

  static const _titles = ['Inicio', 'Tareas', 'Formularios', 'Mapa', 'Más'];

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

  @override
  Widget build(BuildContext context) {
    final body = switch (_tab) {
      0 => HomeScreen(openTab: (t) => setState(() => _tab = t)),
      1 => const TasksScreen(),
      2 => const FormsScreen(),
      3 => const MapScreen(),
      _ => const MoreScreen(),
    };
    return Scaffold(
      appBar: AppBar(
        title: Row(children: [
          Container(
            width: 26,
            height: 26,
            decoration: BoxDecoration(color: C.accent, borderRadius: BorderRadius.circular(7)),
            child: const Center(
                child: Text('A', style: TextStyle(color: C.accentInk, fontWeight: FontWeight.w700))),
          ),
          const SizedBox(width: 10),
          Text(_titles[_tab], style: const TextStyle(fontWeight: FontWeight.w600)),
        ]),
      ),
      body: SafeArea(top: false, child: body),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (t) => setState(() => _tab = t),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home_rounded), label: 'Inicio'),
          NavigationDestination(icon: Icon(Icons.checklist_rounded), label: 'Tareas'),
          NavigationDestination(
              icon: Icon(Icons.assignment_outlined), selectedIcon: Icon(Icons.assignment_rounded), label: 'Formularios'),
          NavigationDestination(icon: Icon(Icons.map_outlined), selectedIcon: Icon(Icons.map_rounded), label: 'Mapa'),
          NavigationDestination(icon: Icon(Icons.menu_rounded), label: 'Más'),
        ],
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
        'Durante tu horario laboral (el que define tu empresa), Avoir Campo registra tu '
        'ubicación precisa, también con la app cerrada, y la envía a tu empresa. Fuera de '
        'horario no la registra.\n\n'
        'Te vamos a pedir: ubicación precisa, "Permitir todo el tiempo", notificaciones y '
        'que la app no se optimice por batería.',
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
        send({'cmd': 'login', 'session': session.toJson()});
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
      body: SafeArea(
        child: Center(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.all(24),
            children: [
              Row(children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(color: C.accent, borderRadius: BorderRadius.circular(10)),
                  child: const Center(
                      child: Text('A',
                          style: TextStyle(color: C.accentInk, fontWeight: FontWeight.w700, fontSize: 20))),
                ),
                const SizedBox(width: 12),
                const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Avoir Campo', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w600)),
                  Text('Gestión de recursos en campo', style: TextStyle(color: C.muted)),
                ]),
              ]),
              const SizedBox(height: 32),
              if (widget.expired)
                const Padding(
                  padding: EdgeInsets.only(bottom: 16),
                  child: StatusChip('Tu sesión venció. Ingresá de nuevo.', C.alarm),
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
                  child: Text(_error!, style: const TextStyle(color: C.alarm)),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
