// Tareas asignadas (app_my_tasks): iniciar, completar formulario asociado, finalizar, cómo llegar.
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../bridge.dart';
import '../theme.dart';
import 'forms.dart';

const _statusLabel = {'pending': 'Pendiente', 'assigned': 'Asignada', 'in_progress': 'En curso'};

Color _statusColor(String? s) => s == 'in_progress' ? C.accent : C.recent;

Future<void> openDirections(double lat, double lon) =>
    launchUrl(Uri.parse('https://www.google.com/maps/dir/?api=1&destination=$lat,$lon'),
        mode: LaunchMode.externalApplication);

class TasksScreen extends StatefulWidget {
  const TasksScreen({super.key});

  @override
  State<TasksScreen> createState() => _TasksScreenState();
}

class _TasksScreenState extends State<TasksScreen> {
  List<Map<String, dynamic>>? _tasks;
  bool _offline = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final r = await rpc('app_my_tasks');
    if (!mounted) return;
    setState(() {
      _offline = r == null;
      if (r is List) _tasks = r.cast<Map<String, dynamic>>();
    });
  }

  @override
  Widget build(BuildContext context) {
    final tasks = _tasks;
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          if (_offline)
            const Padding(
                padding: EdgeInsets.only(top: 8), child: StatusChip('Sin conexión: deslizá para reintentar', C.recent)),
          if (tasks == null && !_offline)
            const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()))
          else if ((tasks ?? const []).isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 48),
              child: Column(children: [
                Icon(Icons.task_alt_rounded, size: 48, color: C.faint),
                SizedBox(height: 12),
                Text('No tenés tareas pendientes.', style: TextStyle(color: C.muted)),
              ]),
            )
          else
            for (final t in tasks!) ...[
              const SizedBox(height: 10),
              _TaskCard(task: t, onChanged: _load),
            ],
        ],
      ),
    );
  }
}

class _TaskCard extends StatelessWidget {
  const _TaskCard({required this.task, required this.onChanged});

  final Map<String, dynamic> task;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final when = DateTime.tryParse(task['scheduled_at'] as String? ?? '')?.toLocal();
    final place = task['place'] as Map<String, dynamic>?;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () async {
          await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => TaskPage(task: task)));
          onChanged();
        },
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(
                child: Text(task['title'] as String? ?? 'Tarea',
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
              ),
              StatusChip(_statusLabel[task['status']] ?? '${task['status']}', _statusColor(task['status'] as String?)),
            ]),
            if (when != null || place != null) ...[
              const SizedBox(height: 8),
              Wrap(spacing: 14, runSpacing: 4, children: [
                if (when != null) _meta(Icons.schedule_rounded, '${ddmm(when)} ${hhmm(when)}'),
                if (place != null) _meta(Icons.place_outlined, place['name'] as String? ?? 'Lugar'),
              ]),
            ],
          ]),
        ),
      ),
    );
  }
}

Widget _meta(IconData i, String t) => Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(i, size: 15, color: C.faint),
      const SizedBox(width: 4),
      Text(t, style: const TextStyle(color: C.muted, fontSize: 13)),
    ]);

class TaskPage extends StatefulWidget {
  const TaskPage({super.key, required this.task});

  final Map<String, dynamic> task;

  @override
  State<TaskPage> createState() => _TaskPageState();
}

class _TaskPageState extends State<TaskPage> {
  late String _status = widget.task['status'] as String? ?? 'pending';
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
              controller: ctl,
              minLines: 2,
              maxLines: 4,
              decoration: const InputDecoration(labelText: 'Observaciones (opcional)')),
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
      'p_task': widget.task['id'],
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
        ? forms.cast<Map<String, dynamic>>().where((f) => f['id'] == widget.task['form_template_id']).firstOrNull
        : null;
    if (t == null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('No se pudo abrir el formulario: revisá la conexión.')));
      return;
    }
    final sent = await Navigator.push<bool>(
        context, MaterialPageRoute(builder: (_) => FormFillPage(template: t, taskId: widget.task['id'] as String)));
    if (sent == true) setState(() => _formDone = true);
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.task;
    final when = DateTime.tryParse(t['scheduled_at'] as String? ?? '')?.toLocal();
    final place = t['place'] as Map<String, dynamic>?;
    final hasForm = t['form_template_id'] != null;
    return Scaffold(
      appBar: AppBar(title: const Text('Tarea')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(t['title'] as String? ?? 'Tarea', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          Align(
              alignment: Alignment.centerLeft,
              child: StatusChip(_statusLabel[_status] ?? _status, _statusColor(_status))),
          if ((t['description'] as String?)?.isNotEmpty ?? false) ...[
            const Section('Descripción'),
            Text(t['description'] as String, style: const TextStyle(fontSize: 15, height: 1.4)),
          ],
          const Section('Detalle'),
          Card(
            clipBehavior: Clip.antiAlias,
            child: Column(children: [
              if (when != null)
                ListTile(
                    leading: const Icon(Icons.schedule_rounded),
                    title: Text('${ddmm(when)} · ${hhmm(when)}'),
                    subtitle: const Text('Programada', style: TextStyle(color: C.muted))),
              if (t['type'] != null)
                ListTile(
                    leading: const Icon(Icons.label_outline_rounded),
                    title: Text('${t['type']}'),
                    subtitle: const Text('Tipo', style: TextStyle(color: C.muted))),
              if (place != null)
                ListTile(
                  leading: const Icon(Icons.place_outlined),
                  title: Text(place['name'] as String? ?? 'Lugar'),
                  subtitle: Text('Radio ${place['radius_m'] ?? '—'} m', style: const TextStyle(color: C.muted)),
                  trailing: TextButton.icon(
                    icon: const Icon(Icons.directions_rounded, size: 18),
                    label: const Text('Cómo llegar'),
                    onPressed: () =>
                        openDirections((place['lat'] as num).toDouble(), (place['lon'] as num).toDouble()),
                  ),
                ),
            ]),
          ),
          const SizedBox(height: 24),
          if (hasForm) ...[
            OutlinedButton.icon(
              icon: Icon(_formDone ? Icons.check_circle_rounded : Icons.assignment_outlined, size: 18),
              label: Text(_formDone ? 'Formulario completado' : 'Completar formulario'),
              onPressed: _openForm,
            ),
            const SizedBox(height: 10),
          ],
          if (_status != 'in_progress')
            FilledButton.icon(
              icon: const Icon(Icons.play_arrow_rounded),
              label: const Text('Iniciar tarea'),
              onPressed: _busy ? null : () => _set('in_progress'),
            )
          else
            FilledButton.icon(
              icon: const Icon(Icons.check_rounded),
              label: const Text('Finalizar tarea'),
              onPressed: _busy ? null : () => _set('done'),
            ),
        ],
      ),
    );
  }
}
