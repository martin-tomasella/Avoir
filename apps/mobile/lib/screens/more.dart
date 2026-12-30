// Más: mi horario, pedido de ausencia, diagnóstico del equipo y cuenta.
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';

import '../brand.dart';
import '../bridge.dart';
import '../config.dart';
import '../theme.dart';
import 'patrols.dart';
import 'safety.dart';
import 'visits.dart';

class MoreScreen extends StatelessWidget {
  const MoreScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Map<String, dynamic>?>(
      valueListenable: svc,
      builder: (context, snap, _) {
        final s = snap ?? const <String, dynamic>{};
        final inHours = s['in_hours'] == true;
        void go(Widget w) => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => w));
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            Card(
              child: ListTile(
                leading: CircleAvatar(
                    backgroundColor: C.surface3, child: Icon(Icons.person_rounded, color: C.accent)),
                title: Text(s['email'] as String? ?? '—'),
                subtitle: Text('Cuenta de ${brandName()}', style: const TextStyle(color: C.muted)),
              ),
            ),
            const Section('Jornada'),
            Card(
              clipBehavior: Clip.antiAlias,
              child: Column(children: [
                ListTile(
                  leading: const Icon(Icons.calendar_month_rounded),
                  title: const Text('Mi horario'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => go(const SchedulePage()),
                ),
                const Divider(),
                ListTile(
                  leading: const Icon(Icons.event_busy_rounded),
                  title: const Text('Solicitar ausencia'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => go(const AbsencePage()),
                ),
              ]),
            ),
            const Section('Campo'),
            Card(
              clipBehavior: Clip.antiAlias,
              child: Column(children: [
                ListTile(
                  leading: const Icon(Icons.storefront_rounded),
                  title: const Text('Mis visitas'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => go(const VisitsPage()),
                ),
                const Divider(),
                ListTile(
                  leading: const Icon(Icons.route_rounded),
                  title: const Text('Rondas'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => go(const PatrolsPage()),
                ),
                const Divider(),
                ListTile(
                  leading: const Icon(Icons.shield_outlined),
                  title: const Text('Hombre solo'),
                  subtitle: const Text('Control de seguridad y pánico silencioso', style: TextStyle(color: C.muted)),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => go(const SafetyPage()),
                ),
              ]),
            ),
            const Section('Equipo'),
            Card(
              clipBehavior: Clip.antiAlias,
              child: ListTile(
                leading: const Icon(Icons.health_and_safety_outlined),
                title: const Text('Diagnóstico'),
                subtitle: const Text('Permisos, GPS, batería y envíos', style: TextStyle(color: C.muted)),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => go(const DiagnosticsPage()),
              ),
            ),
            const SizedBox(height: 24),
            OutlinedButton.icon(
              icon: const Icon(Icons.logout_rounded, size: 18),
              label: Text(inHours ? 'En horario no se puede cerrar sesión' : 'Cerrar sesión'),
              onPressed: inHours ? null : () => send({'cmd': 'logout'}),
            ),
            const SizedBox(height: 16),
            Center(child: Text('${brandName()} Campo $appVersion', style: const TextStyle(color: C.faint, fontSize: 12))),
          ],
        );
      },
    );
  }
}

const _days = ['Lunes', 'Martes', 'Miércoles', 'Jueves', 'Viernes', 'Sábado', 'Domingo'];

class SchedulePage extends StatelessWidget {
  const SchedulePage({super.key});

  @override
  Widget build(BuildContext context) {
    final s = svc.value ?? const <String, dynamic>{};
    final today = DateTime.now();
    final day0 = DateTime(today.year, today.month, today.day);
    final byDay = <DateTime, List<String>>{};
    for (final w in (s['windows'] as List? ?? const []).cast<List>()) {
      final a = DateTime.parse(w[0] as String).toLocal(), b = DateTime.parse(w[1] as String).toLocal();
      final d = DateTime(a.year, a.month, a.day);
      if (d.isBefore(day0)) continue;
      (byDay[d] ??= []).add('${hhmm(a)} – ${hhmm(b)}');
    }
    final days = [for (var i = 0; i < 7; i++) DateTime(today.year, today.month, today.day + i)];
    return Scaffold(
      appBar: AppBar(title: const Text('Mi horario')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (s['schedule'] != true)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: Text('Tu empresa todavía no te asignó un horario: la ubicación se registra siempre.',
                    style: TextStyle(color: C.muted)),
              ),
            )
          else
            Card(
              clipBehavior: Clip.antiAlias,
              child: Column(children: [
                for (final (i, d) in days.indexed) ...[
                  if (i > 0) const Divider(),
                  ListTile(
                    title: Text('${i == 0 ? 'Hoy' : _days[d.weekday - 1]} ${ddmm(d)}'),
                    trailing: Text(byDay[d]?.join('  ·  ') ?? 'Franco',
                        style: TextStyle(color: byDay[d] == null ? C.faint : C.text)),
                  ),
                ],
              ]),
            ),
          const Padding(
            padding: EdgeInsets.all(8),
            child: Text('Feriados, ausencias aprobadas y horas extra ya están incluidos.',
                style: TextStyle(color: C.faint, fontSize: 12.5)),
          ),
        ],
      ),
    );
  }
}

const absenceReasons = {'illness': 'Enfermedad', 'permission': 'Permiso', 'personal': 'Personal', 'other': 'Otro'};

class AbsencePage extends StatefulWidget {
  const AbsencePage({super.key});

  @override
  State<AbsencePage> createState() => _AbsencePageState();
}

class _AbsencePageState extends State<AbsencePage> {
  String _reason = 'illness';
  DateTimeRange? _range;
  final _note = TextEditingController();

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final r = _range;
    return Scaffold(
      appBar: AppBar(title: const Text('Solicitar ausencia')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text('Tu supervisor recibe el pedido y lo aprueba desde la web.', style: TextStyle(color: C.muted)),
          const Section('Motivo'),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final e in absenceReasons.entries)
              ChoiceChip(
                  label: Text(e.value), selected: _reason == e.key, onSelected: (_) => setState(() => _reason = e.key)),
          ]),
          const Section('Días'),
          OutlinedButton.icon(
            icon: const Icon(Icons.date_range_rounded, size: 18),
            label: Text(r == null ? 'Elegir desde / hasta' : '${ddmm(r.start)} al ${ddmm(r.end)}'),
            onPressed: () async {
              final now = DateTime.now();
              final p = await showDateRangePicker(
                  context: context,
                  firstDate: now.subtract(const Duration(days: 30)),
                  lastDate: now.add(const Duration(days: 365)));
              if (p != null) setState(() => _range = p);
            },
          ),
          const Section('Nota'),
          TextField(
              controller: _note,
              minLines: 2,
              maxLines: 4,
              maxLength: 200,
              decoration: const InputDecoration(labelText: 'Opcional')),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: r == null
                ? null
                : () {
                    send({
                      'cmd': 'absence',
                      'reason': _reason,
                      'from': DateTime(r.start.year, r.start.month, r.start.day).toUtc().toIso8601String(),
                      'to': DateTime(r.end.year, r.end.month, r.end.day + 1).toUtc().toIso8601String(),
                      'note': _note.text.trim(),
                    });
                    Navigator.pop(context);
                    ScaffoldMessenger.of(context)
                        .showSnackBar(const SnackBar(content: Text('Pedido de ausencia enviado')));
                  },
            child: const Text('Enviar pedido'),
          ),
        ],
      ),
    );
  }
}

class DiagnosticsPage extends StatefulWidget {
  const DiagnosticsPage({super.key});

  @override
  State<DiagnosticsPage> createState() => _DiagnosticsPageState();
}

class _DiagnosticsPageState extends State<DiagnosticsPage> with WidgetsBindingObserver {
  Map<String, bool>? _checks;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _check();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _check(); // volvió de Ajustes
  }

  Future<void> _check() async {
    final c = {
      'gps': await Geolocator.isLocationServiceEnabled(),
      'always': await Permission.locationAlways.isGranted,
      'precise': (await Geolocator.getLocationAccuracy()) == LocationAccuracyStatus.precise,
      'notif': await Permission.notification.isGranted,
      'battery': await FlutterForegroundTask.isIgnoringBatteryOptimizations,
    };
    if (mounted) setState(() => _checks = c);
  }

  @override
  Widget build(BuildContext context) {
    final c = _checks;
    final s = svc.value ?? const <String, dynamic>{};
    final last = DateTime.tryParse(s['last_sent'] as String? ?? '')?.toLocal();
    final reg = s['register'] as int? ?? 0;
    Widget row(String title, bool? ok, String fix, Future<Object?> Function() action) => ListTile(
          leading: Icon(ok == true ? Icons.check_circle_rounded : Icons.error_rounded,
              color: ok == true ? C.online : C.alarm),
          title: Text(title),
          subtitle: ok == true ? null : Text(fix, style: const TextStyle(color: C.muted)),
          trailing: ok == true ? null : TextButton(onPressed: action, child: const Text('Corregir')),
        );
    return Scaffold(
      appBar: AppBar(title: const Text('Diagnóstico')),
      body: c == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Card(
                  clipBehavior: Clip.antiAlias,
                  child: Column(children: [
                    row('GPS encendido', c['gps'], 'Activá la ubicación del teléfono.', Geolocator.openLocationSettings),
                    const Divider(),
                    row('Ubicación "todo el tiempo"', c['always'], 'Sin esto la ubicación se corta con la app cerrada.',
                        () => Permission.locationAlways.request()),
                    const Divider(),
                    row('Ubicación precisa', c['precise'], 'La ubicación aproximada no sirve para el recorrido.',
                        Geolocator.openAppSettings),
                    const Divider(),
                    row('Notificaciones', c['notif'], 'Se usan para mostrar el estado del seguimiento.',
                        () => Permission.notification.request()),
                    const Divider(),
                    row('Batería sin restricciones', c['battery'], 'El ahorro de batería puede cortar el seguimiento.',
                        FlutterForegroundTask.requestIgnoreBatteryOptimization),
                  ]),
                ),
                const Section('Envíos'),
                Card(
                  clipBehavior: Clip.antiAlias,
                  child: Column(children: [
                    ListTile(title: const Text('Último envío'), trailing: Text(last == null ? '—' : hhmm(last))),
                    const Divider(),
                    ListTile(title: const Text('En cola'), trailing: Text('${s['pending'] ?? 0}')),
                    const Divider(),
                    ListTile(
                        title: const Text('Registro del equipo'),
                        trailing: Text(reg >= 200 && reg < 300 ? 'OK' : 'Error $reg')),
                    const Divider(),
                    ListTile(
                      title: const Text('ID de instalación'),
                      subtitle: Text('${s['install'] ?? '—'}', style: const TextStyle(color: C.muted, fontSize: 12)),
                    ),
                  ]),
                ),
              ],
            ),
    );
  }
}
