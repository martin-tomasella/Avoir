import 'dart:async';

import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';

import 'brand.dart';
import 'bridge.dart';
import 'config.dart';
import 'screens/forms.dart';
import 'screens/home.dart';
import 'screens/messages.dart';
import 'screens/more.dart';
import 'screens/safety.dart';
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
  await loadBrand();
  runApp(const AvoirApp());
}

class AvoirApp extends StatelessWidget {
  const AvoirApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Map<String, dynamic>>(
      valueListenable: brand,
      // La clave obliga a redibujar todo: los colores de la marca no viajan por el árbol de widgets.
      builder: (context, b, _) => MaterialApp(
        key: ValueKey(b.toString()),
        title: '${brandName()} Campo',
        debugShowCheckedModeBanner: false,
        theme: avoirTheme(),
        home: ValueListenableBuilder<Map<String, dynamic>?>(
          valueListenable: svc,
          builder: (context, s, _) =>
              s?['signed_in'] == true ? const Shell() : LoginPage(expired: s?['auth_lost'] == true),
        ),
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
  Timer? _poll;

  static const _titles = ['Operación', 'Tareas', 'Formularios', 'Mensajes', 'Más'];

  @override
  void initState() {
    super.initState();
    svcError.addListener(_onError);
    loadMessages(); // contador de no leídos
    refreshBrand();
    _poll = Timer.periodic(const Duration(minutes: 1), (_) {
      if (_tab != 3) loadMessages();
    });
  }

  @override
  void dispose() {
    _poll?.cancel();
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
      3 => const MessagesScreen(),
      _ => const MoreScreen(),
    };
    return Scaffold(
      // Operación tiene su propio encabezado de "consola".
      appBar: _tab == 0 ? null : AppBar(title: Text(_titles[_tab].toUpperCase())),
      body: Stack(children: [SafeArea(top: _tab == 0, child: body), const LonePrompt()]),
      bottomNavigationBar: ListenableBuilder(
        listenable: Listenable.merge([latestMessage, lastSeenMessage]),
        builder: (context, _) {
          final unread = latestMessage.value > lastSeenMessage.value;
          return NavigationBar(
            selectedIndex: _tab,
            onDestinationSelected: (t) => setState(() => _tab = t),
            destinations: [
              const NavigationDestination(icon: Icon(Icons.radar_rounded), label: 'Operación'),
              const NavigationDestination(icon: Icon(Icons.checklist_rounded), label: 'Tareas'),
              const NavigationDestination(
                  icon: Icon(Icons.assignment_outlined), selectedIcon: Icon(Icons.assignment_rounded), label: 'Formularios'),
              NavigationDestination(
                icon: Badge(isLabelVisible: unread, backgroundColor: C.alarm, child: const Icon(Icons.forum_outlined)),
                selectedIcon: const Icon(Icons.forum_rounded),
                label: 'Mensajes',
              ),
              const NavigationDestination(icon: Icon(Icons.menu_rounded), label: 'Más'),
            ],
          );
        },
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
      content: Text(
        'Durante tu horario laboral (el que define tu empresa), ${brandName()} Campo registra tu '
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
  // Beacons de herramientas y aviso de hombre solo con la app en segundo plano.
  await [Permission.bluetoothScan, Permission.bluetoothConnect].request();
  if (!await FlutterForegroundTask.canDrawOverlays) await FlutterForegroundTask.openSystemAlertWindowSettings();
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
                if (brand.value['logo_url'] == null) ...[
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(color: C.accent, borderRadius: BorderRadius.circular(10)),
                    child: Center(
                        child: Text(brandName()[0].toUpperCase(),
                            style: TextStyle(color: C.accentInk, fontWeight: FontWeight.w700, fontSize: 20))),
                  ),
                  const SizedBox(width: 12),
                ],
                const Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    BrandTitle(26),
                    Text('Comando de recursos en campo', style: TextStyle(color: C.muted)),
                  ]),
                ),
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
