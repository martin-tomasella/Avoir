// Operación: estado de servicio, mapa táctico con las tareas por prioridad, despacho,
// jornada (entrada, salida y pausas) y SOS.
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../bridge.dart';
import '../collector.dart' show PanicState;
import '../field.dart';
import '../theme.dart';
import 'map.dart';
import 'tasks.dart';

const pauseReasons = ['Almuerzo', 'Descanso', 'Trámite personal', 'Reunión', 'Otro'];

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.openTab});

  final void Function(int tab) openTab;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  List<Job>? _jobs;
  LatLng? _fallbackMe;
  String _filter = 'all';
  Timer? _clock;

  @override
  void initState() {
    super.initState();
    _load();
    _clock = Timer.periodic(const Duration(minutes: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _clock?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final j = await loadJobs();
    if (myPos() == null) {
      try {
        final p = await Geolocator.getLastKnownPosition();
        if (p != null) _fallbackMe = LatLng(p.latitude, p.longitude);
      } on Exception {
        // sin posición: el mapa encuadra solo las tareas
      }
    }
    if (mounted) setState(() => _jobs = j ?? _jobs ?? const []);
  }

  Future<void> _openJob(Job j) async {
    await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => TaskPage(job: j)));
    _load();
  }

  Future<void> _pause(bool paused) async {
    if (paused) return send({'cmd': 'pause', 'reason': null});
    final reason = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Section('Motivo de la pausa'),
          for (final r in pauseReasons) ListTile(title: Text(r), onTap: () => Navigator.pop(ctx, r)),
        ]),
      ),
    );
    if (reason != null) send({'cmd': 'pause', 'reason': reason});
  }

  Future<void> _shift(bool start) async {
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
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(start ? 'Entrada registrada' : 'Salida registrada')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Map<String, dynamic>?>(
      valueListenable: svc,
      builder: (context, snap, _) {
        final s = snap ?? const <String, dynamic>{};
        final me = myPos() ?? _fallbackMe;
        final jobs = _jobs ?? const <Job>[];
        final shown = jobs.where((j) => jobMatches(j, _filter)).toList();
        final critical = jobs.where((j) => j.priority == 'critical').length;
        final tracking = s['tracking'] == true;
        final inHours = s['in_hours'] == true;
        final pendingForms = (s['forms'] as List? ?? const []).where((f) => (f as Map)['sent'] != true).length;
        final panic = PanicState.values.asNameMap()[s['panic']] ?? PanicState.idle;

        return RefreshIndicator(
          onRefresh: _load,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
            children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Text('AVOIR // CAMPO',
                        style: TextStyle(fontFamily: hud, fontSize: 28, fontWeight: FontWeight.w700, letterSpacing: 1.4)),
                    const SizedBox(height: 8),
                    Wrap(spacing: 8, runSpacing: 8, children: [
                      tracking
                          ? StatusChip('En servicio // ${jobs.length} activas', C.online, icon: Icons.check_circle_rounded)
                          : inHours
                              ? const StatusChip('Ubicación detenida', C.alarm, icon: Icons.location_disabled_rounded)
                              : const StatusChip('Fuera de horario', C.offline, icon: Icons.nightlight_round),
                      if (critical > 0) StatusChip('$critical crítica${critical > 1 ? 's' : ''}', C.alarm, icon: Icons.warning_amber_rounded),
                    ]),
                  ]),
                ),
                SosButton(
                  state: panic,
                  onFire: () {
                    unawaited(HapticFeedback.heavyImpact());
                    send({'cmd': 'panic'});
                  },
                ),
              ]),
              if (panic != PanicState.idle) ...[
                const SizedBox(height: 10),
                StatusChip(
                  switch (panic) {
                    PanicState.sending => 'Enviando alerta SOS…',
                    PanicState.received => 'Alerta SOS recibida por tu empresa',
                    _ => 'Sin señal: reintentando la alerta SOS',
                  },
                  panic == PanicState.received ? C.online : C.alarm,
                  icon: Icons.sos_rounded,
                ),
              ],
              const SizedBox(height: 16),
              FilterChips(options: jobFilters, value: _filter, onChanged: (v) => setState(() => _filter = v)),
              const Section('Mapa táctico'),
              TacticalMap(
                jobs: shown,
                me: me,
                height: 270,
                label: '${shown.length} ${shown.length == 1 ? 'tarea' : 'tareas'} en el mapa',
                onTapJob: _openJob,
                onExpand: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const MapPage())),
              ),
              Section('Despacho', action: jobs.isEmpty ? null : 'Ver todas', onAction: () => widget.openTab(1)),
              if (_jobs == null)
                const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))
              else if (shown.isEmpty)
                AccentCard(
                  color: C.online,
                  child: Text(jobs.isEmpty ? 'No tenés tareas asignadas.' : 'No hay tareas con este filtro.',
                      style: const TextStyle(color: C.muted)),
                )
              else
                for (final j in shown.take(3)) ...[
                  JobCard(job: j, me: me, onTap: () => _openJob(j)),
                  const SizedBox(height: 10),
                ],
              const Section('Jornada'),
              _WorkdayCard(s: s, onShift: _shift, onPause: _pause),
              const Section('Estado'),
              Row(children: [
                _Tile('Pendientes', '${jobs.where((j) => !j.inProgress).length}', C.recent),
                const SizedBox(width: 10),
                _Tile('En curso', '${jobs.where((j) => j.inProgress).length}', C.online),
                const SizedBox(width: 10),
                _Tile('Sin enviar', '${(s['pending'] as int? ?? 0) + pendingForms}', pendingForms > 0 ? C.orange : C.accent),
              ]),
            ],
          ),
        );
      },
    );
  }
}

class _WorkdayCard extends StatelessWidget {
  const _WorkdayCard({required this.s, required this.onShift, required this.onPause});

  final Map<String, dynamic> s;
  final void Function(bool start) onShift;
  final void Function(bool paused) onPause;

  @override
  Widget build(BuildContext context) {
    final open = s['shift_open'] == true;
    final since = DateTime.tryParse(s['shift_since'] as String? ?? '')?.toLocal();
    final pause = s['pause'] as Map<String, dynamic>?;
    final pauseSince = DateTime.tryParse(pause?['since'] as String? ?? '')?.toLocal();
    final color = !open ? C.faint : pause != null ? C.recent : C.online;
    return AccentCard(
      color: color,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
            child: Meta(
              !open ? 'Sin marcar' : pause != null ? 'En pausa · ${pause['reason']}' : 'Trabajando',
              !open
                  ? 'Marcá tu entrada al empezar'
                  : pause != null && pauseSince != null
                      ? 'Desde ${hhmm(pauseSince)} · ${_dur(DateTime.now().difference(pauseSince))}'
                      : since != null
                          ? 'Entrada ${hhmm(since)} · ${_dur(DateTime.now().difference(since))}'
                          : '',
            ),
          ),
          Icon(!open ? Icons.badge_outlined : pause != null ? Icons.coffee_rounded : Icons.timer_outlined, color: color),
        ]),
        const SizedBox(height: 14),
        Row(children: [
          Expanded(
            child: FilledButton.icon(
              style: open ? FilledButton.styleFrom(backgroundColor: C.surface3, foregroundColor: C.text) : null,
              icon: Icon(open ? Icons.logout_rounded : Icons.login_rounded, size: 18),
              label: Text(open ? 'SALIDA' : 'MARCAR ENTRADA'),
              onPressed: () => onShift(!open),
            ),
          ),
          if (open) ...[
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                icon: Icon(pause != null ? Icons.play_arrow_rounded : Icons.pause_rounded, size: 18),
                label: Text(pause != null ? 'RETOMAR' : 'PAUSA'),
                onPressed: () => onPause(pause != null),
              ),
            ),
          ],
        ]),
      ]),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile(this.label, this.value, this.color);

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) => Expanded(
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: C.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: C.line),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(value, style: TextStyle(fontFamily: hud, fontSize: 30, fontWeight: FontWeight.w700, color: color, height: 1)),
            const SizedBox(height: 4),
            Text(label.toUpperCase(),
                style: const TextStyle(fontFamily: hud, fontSize: 12, color: C.faint, fontWeight: FontWeight.w600, letterSpacing: .8)),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(2),
              child: LinearProgressIndicator(value: 1, minHeight: 3, color: color.withValues(alpha: .7), backgroundColor: C.line),
            ),
          ]),
        ),
      );
}

String _dur(Duration d) => d.inHours > 0 ? '${d.inHours} h ${d.inMinutes % 60} min' : '${d.inMinutes} min';

/// SOS: mantener 1,5 s. El anillo muestra el progreso.
class SosButton extends StatefulWidget {
  const SosButton({super.key, required this.onFire, required this.state});

  final VoidCallback onFire;
  final PanicState state;

  @override
  State<SosButton> createState() => _SosButtonState();
}

class _SosButtonState extends State<SosButton> with SingleTickerProviderStateMixin {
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
    return Semantics(
      button: true,
      label: 'SOS: mantener presionado para pedir ayuda',
      child: Listener(
        onPointerDown: sending ? null : (_) => _c.forward(from: 0),
        onPointerUp: (_) => _release(),
        onPointerCancel: (_) => _release(),
        child: AnimatedBuilder(
          animation: _c,
          builder: (context, _) => Column(children: [
            SizedBox(
              width: 62,
              height: 62,
              child: Stack(fit: StackFit.expand, children: [
                CircularProgressIndicator(value: _c.value, strokeWidth: 4, color: C.alarm, backgroundColor: C.alarm.withValues(alpha: .15)),
                Padding(
                  padding: const EdgeInsets.all(6),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: C.alarm.withValues(alpha: .18 + _c.value * .6),
                      boxShadow: [BoxShadow(color: C.alarm.withValues(alpha: .45), blurRadius: 16)],
                    ),
                    child: const Center(
                      child: Text('SOS', style: TextStyle(fontFamily: hud, fontWeight: FontWeight.w700, fontSize: 18, color: C.text)),
                    ),
                  ),
                ),
              ]),
            ),
            const SizedBox(height: 4),
            const Text('MANTENER', style: TextStyle(fontFamily: hud, fontSize: 10.5, color: C.faint, letterSpacing: .8)),
          ]),
        ),
      ),
    );
  }
}
