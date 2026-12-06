// Inicio: estado del seguimiento, jornada (fichaje y pausas), resumen del día y pánico.
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../bridge.dart';
import '../collector.dart' show PanicState;
import '../theme.dart';

const pauseReasons = ['Almuerzo', 'Descanso', 'Trámite personal', 'Reunión', 'Otro'];

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.openTab});

  final void Function(int tab) openTab;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int? _tasks;
  Timer? _clock;

  @override
  void initState() {
    super.initState();
    _loadTasks();
    _clock = Timer.periodic(const Duration(minutes: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _clock?.cancel();
    super.dispose();
  }

  Future<void> _loadTasks() async {
    final r = await rpc('app_my_tasks');
    if (mounted && r is List) setState(() => _tasks = r.length);
  }

  Future<void> _pause(bool paused) async {
    if (paused) return send({'cmd': 'pause', 'reason': null});
    final reason = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text('¿Por qué pausás?', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
          ),
          for (final r in pauseReasons) ListTile(title: Text(r), onTap: () => Navigator.pop(ctx, r)),
        ]),
      ),
    );
    if (reason != null) send({'cmd': 'pause', 'reason': reason});
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Map<String, dynamic>?>(
      valueListenable: svc,
      builder: (context, snap, _) {
        final s = snap ?? const <String, dynamic>{};
        final email = s['email'] as String? ?? '';
        final name = email.split('@').first;
        final tracking = s['tracking'] == true;
        final inHours = s['in_hours'] == true;
        final open = s['shift_open'] == true;
        final since = DateTime.tryParse(s['shift_since'] as String? ?? '')?.toLocal();
        final pause = s['pause'] as Map<String, dynamic>?;
        final pauseSince = DateTime.tryParse(pause?['since'] as String? ?? '')?.toLocal();
        final last = DateTime.tryParse(s['last_sent'] as String? ?? '')?.toLocal();
        final pending = s['pending'] as int? ?? 0;
        final pendingForms = (s['forms'] as List? ?? const []).where((f) => (f as Map)['sent'] != true).length;
        final panic = PanicState.values.asNameMap()[s['panic']] ?? PanicState.idle;

        return RefreshIndicator(
          onRefresh: _loadTasks,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            children: [
              Text(name.isEmpty ? 'Hola' : 'Hola, $name',
                  style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: tracking
                    ? const StatusChip('Ubicación activa', C.online)
                    : inHours
                        ? const StatusChip('Ubicación detenida: revisá permisos y GPS', C.alarm)
                        : const StatusChip('Fuera de horario', C.offline),
              ),
              const Section('Jornada'),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Text(
                      !open
                          ? 'Sin marcar entrada'
                          : pause != null
                              ? 'En pausa · ${pause['reason']}'
                              : 'Trabajando',
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      !open
                          ? 'Marcá tu entrada al empezar.'
                          : pause != null && pauseSince != null
                              ? 'Desde las ${hhmm(pauseSince)} (${_dur(DateTime.now().difference(pauseSince))})'
                              : since != null
                                  ? 'Entrada ${hhmm(since)} · ${_dur(DateTime.now().difference(since))}'
                                  : '',
                      style: const TextStyle(color: C.muted),
                    ),
                    const SizedBox(height: 16),
                    Row(children: [
                      Expanded(
                        child: FilledButton.icon(
                          icon: Icon(open ? Icons.logout_rounded : Icons.login_rounded, size: 18),
                          label: Text(open ? 'Marcar salida' : 'Marcar entrada'),
                          onPressed: () => _confirmShift(!open),
                        ),
                      ),
                      if (open) ...[
                        const SizedBox(width: 10),
                        Expanded(
                          child: OutlinedButton.icon(
                            icon: Icon(pause != null ? Icons.play_arrow_rounded : Icons.pause_rounded, size: 18),
                            label: Text(pause != null ? 'Retomar' : 'Pausa'),
                            onPressed: () => _pause(pause != null),
                          ),
                        ),
                      ],
                    ]),
                  ]),
                ),
              ),
              const Section('Hoy'),
              Card(
                clipBehavior: Clip.antiAlias,
                child: Column(children: [
                  ListTile(
                    leading: const Icon(Icons.checklist_rounded),
                    title: const Text('Tareas pendientes'),
                    trailing: Text(_tasks == null ? '—' : '$_tasks',
                        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
                    onTap: () => widget.openTab(1),
                  ),
                  const Divider(),
                  ListTile(
                    leading: const Icon(Icons.assignment_outlined),
                    title: const Text('Formularios'),
                    subtitle: pendingForms > 0
                        ? Text('$pendingForms sin enviar (se envían al tener señal)',
                            style: const TextStyle(color: C.recent))
                        : null,
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => widget.openTab(2),
                  ),
                  const Divider(),
                  ListTile(
                    leading: const Icon(Icons.sync_rounded),
                    title: const Text('Sincronización'),
                    subtitle: Text(
                      '${last == null ? 'Sin envíos todavía' : 'Último envío ${hhmm(last)}'}'
                      '${pending > 0 ? ' · $pending en cola' : ''}',
                      style: const TextStyle(color: C.muted),
                    ),
                  ),
                ]),
              ),
              const Section('Emergencia'),
              PanicButton(
                state: panic,
                onFire: () {
                  unawaited(HapticFeedback.heavyImpact());
                  send({'cmd': 'panic'});
                },
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _confirmShift(bool start) async {
    if (!start) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('¿Marcar salida?'),
          content: const Text('Se registra tu salida con la hora y la ubicación actuales.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Marcar salida')),
          ],
        ),
      );
      if (ok != true) return;
    }
    send({'cmd': 'shift', 'start': start});
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(start ? 'Entrada registrada' : 'Salida registrada')));
    }
  }
}

String _dur(Duration d) => d.inHours > 0 ? '${d.inHours} h ${d.inMinutes % 60} min' : '${d.inMinutes} min';

/// Pánico: mantener 1,5 s. El fondo se llena mientras se mantiene.
class PanicButton extends StatefulWidget {
  const PanicButton({super.key, required this.onFire, required this.state});

  final VoidCallback onFire;
  final PanicState state;

  @override
  State<PanicButton> createState() => _PanicButtonState();
}

class _PanicButtonState extends State<PanicButton> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1500))
    ..addStatusListener((s) {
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
    final sending = widget.state == PanicState.sending;
    final text = switch (widget.state) {
      PanicState.idle => 'Mantené presionado para pedir ayuda',
      PanicState.sending => 'Enviando alerta…',
      PanicState.received => 'Alerta recibida por tu empresa',
      PanicState.queued => 'Sin señal: reintentando el envío',
    };
    return Semantics(
      button: true,
      label: 'Botón de pánico, mantener presionado',
      child: Listener(
        onPointerDown: sending ? null : (_) => _c.forward(from: 0),
        onPointerUp: (_) => _release(),
        onPointerCancel: (_) => _release(),
        child: AnimatedBuilder(
          animation: _c,
          builder: (context, _) => Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: C.alarm.withValues(alpha: .12 + _c.value * .3),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: C.alarm.withValues(alpha: .5)),
            ),
            child: Row(children: [
              SizedBox(
                width: 48,
                height: 48,
                child: Stack(fit: StackFit.expand, children: [
                  CircularProgressIndicator(value: _c.value, strokeWidth: 4, color: C.alarm),
                  const Icon(Icons.sos_rounded, color: C.alarm, size: 26),
                ]),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('Pánico', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: C.alarm)),
                  Text(text, style: const TextStyle(color: C.muted)),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
