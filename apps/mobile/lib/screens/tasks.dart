// Tareas asignadas: lista por prioridad con filtros, y ficha con mapa, cómo llegar,
// formulario asociado, iniciar y finalizar.
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../bridge.dart';
import '../field.dart';
import '../theme.dart';
import 'forms.dart';

Future<void> openDirections(double lat, double lon) =>
    launchUrl(Uri.parse('https://www.google.com/maps/dir/?api=1&destination=$lat,$lon'), mode: LaunchMode.externalApplication);

class TasksScreen extends StatefulWidget {
  const TasksScreen({super.key});

  @override
  State<TasksScreen> createState() => _TasksScreenState();
}

class _TasksScreenState extends State<TasksScreen> {
  List<Job>? _jobs;
  bool _offline = false;
  String _filter = 'all';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final j = await loadJobs();
    if (!mounted) return;
    setState(() {
      _offline = j == null;
      _jobs = j ?? _jobs;
    });
  }

  @override
  Widget build(BuildContext context) {
    final me = myPos();
    final shown = (_jobs ?? const <Job>[]).where((j) => jobMatches(j, _filter)).toList();
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          FilterChips(options: jobFilters, value: _filter, onChanged: (v) => setState(() => _filter = v)),
          if (_offline)
            const Padding(padding: EdgeInsets.only(top: 12), child: StatusChip('Sin conexión: deslizá para reintentar', C.recent)),
          const SizedBox(height: 12),
          if (_jobs == null && !_offline)
            const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()))
          else if (shown.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 48),
              child: Column(children: [
                Icon(Icons.task_alt_rounded, size: 48, color: C.faint),
                SizedBox(height: 12),
                Text('No hay tareas para mostrar.', style: TextStyle(color: C.muted)),
              ]),
            )
          else
            for (final j in shown) ...[
              JobCard(
                job: j,
                me: me,
                onTap: () async {
                  await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => TaskPage(job: j)));
                  _load();
                },
              ),
              const SizedBox(height: 10),
            ],
        ],
      ),
    );
  }
}

class TaskPage extends StatefulWidget {
  const TaskPage({super.key, required this.job});

  final Job job;

  @override
  State<TaskPage> createState() => _TaskPageState();
}

class _TaskPageState extends State<TaskPage> {
  late String _status = widget.job.status;
  bool _busy = false;
  bool _formDone = false;

  Future<void> _set(String status) async {
    String? notes;
    if (status == 'done') {
      final ctl = TextEditingController();
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Finalizar tarea'),
          content: TextField(
              controller: ctl, minLines: 2, maxLines: 4, decoration: const InputDecoration(labelText: 'Observaciones (opcional)')),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Finalizar')),
          ],
        ),
      );
      if (ok != true) return;
      notes = ctl.text.trim().isEmpty ? null : ctl.text.trim();
    }
    setState(() => _busy = true);
    final r = await rpc('app_task_set_status', {
      'p_task': widget.job.id,
      'p_status': status,
      'p_ts': DateTime.now().toUtc().toIso8601String(),
      'p_notes': ?notes,
    });
    if (!mounted) return;
    setState(() => _busy = false);
    if (r == null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('No se pudo actualizar: revisá la conexión y reintentá.')));
      return;
    }
    if (status == 'done') {
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Tarea finalizada')));
    } else {
      setState(() => _status = status);
    }
  }

  Future<void> _openForm() async {
    final forms = await rpc('app_forms');
    if (!mounted) return;
    final t = forms is List
        ? forms.cast<Map<String, dynamic>>().where((f) => f['id'] == widget.job.raw['form_template_id']).firstOrNull
        : null;
    if (t == null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('No se pudo abrir el formulario: revisá la conexión.')));
      return;
    }
    final sent = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => FormFillPage(template: t, taskId: widget.job.id)));
    if (sent == true) setState(() => _formDone = true);
  }

  @override
  Widget build(BuildContext context) {
    final j = widget.job;
    final me = myPos();
    final at = j.at;
    final when = j.when;
    final dist = distanceLabel(me, at);
    final hasForm = j.raw['form_template_id'] != null;
    final desc = j.raw['description'] as String?;
    return Scaffold(
      appBar: AppBar(title: Text('TICKET ${j.ticket}')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          if (at != null) TacticalMap(jobs: [j], me: me, focus: j, height: 220),
          const SizedBox(height: 16),
          Row(children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                color: j.typeColor.withValues(alpha: .13),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: j.typeColor.withValues(alpha: .5)),
              ),
              child: Icon(j.icon, color: j.typeColor),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text((j.type ?? 'Tarea').toUpperCase(),
                    style: TextStyle(fontFamily: hud, color: j.typeColor, fontWeight: FontWeight.w700, letterSpacing: 1, fontSize: 15)),
                Text(j.title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600)),
              ]),
            ),
          ]),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [
            StatusChip('Prioridad ${priorityLabel[j.priority] ?? j.priority}', j.color, icon: Icons.flag_rounded),
            StatusChip(
                _status == 'in_progress' ? 'En curso' : _status == 'paused' ? 'Pausada' : 'Pendiente',
                _status == 'in_progress' ? C.online : C.recent),
          ]),
          const SizedBox(height: 16),
          AccentCard(
            color: C.accent,
            child: Wrap(spacing: 24, runSpacing: 12, children: [
              if (dist != null) Meta('Distancia · ETA', dist, icon: Icons.near_me_rounded),
              if (when != null) Meta('Programada', '${ddmm(when)} ${hhmm(when)}', icon: Icons.schedule_rounded),
              if (j.place != null) Meta('Lugar', j.place!['name'] as String? ?? '—', icon: Icons.place_outlined),
            ]),
          ),
          if (desc != null && desc.isNotEmpty) ...[
            const Section('Descripción'),
            Text(desc, style: const TextStyle(fontSize: 15, height: 1.45, color: C.text)),
          ],
          const SizedBox(height: 24),
          if (at != null) ...[
            OutlinedButton.icon(
              icon: const Icon(Icons.directions_rounded, size: 18),
              label: const Text('CÓMO LLEGAR'),
              onPressed: () => openDirections(at.latitude, at.longitude),
            ),
            const SizedBox(height: 10),
          ],
          if (hasForm) ...[
            OutlinedButton.icon(
              icon: Icon(_formDone ? Icons.check_circle_rounded : Icons.assignment_outlined, size: 18),
              label: Text(_formDone ? 'FORMULARIO COMPLETADO' : 'COMPLETAR FORMULARIO'),
              onPressed: _openForm,
            ),
            const SizedBox(height: 10),
          ],
          if (_status != 'in_progress')
            FilledButton.icon(
              icon: const Icon(Icons.play_arrow_rounded),
              label: Text(_status == 'paused' ? 'RETOMAR TAREA' : 'INICIAR TAREA'),
              onPressed: _busy ? null : () => _set('in_progress'),
            )
          else ...[
            // Pausar corta el tramo de horas (almuerzo, traslado, esperar un repuesto).
            OutlinedButton.icon(
              icon: const Icon(Icons.pause_rounded, size: 18),
              label: const Text('PAUSAR'),
              onPressed: _busy ? null : () => _set('paused'),
            ),
            const SizedBox(height: 10),
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: C.online),
              icon: const Icon(Icons.check_rounded),
              label: const Text('FINALIZAR TAREA'),
              onPressed: _busy ? null : () => _set('done'),
            ),
          ],
        ],
      ),
    );
  }
}
