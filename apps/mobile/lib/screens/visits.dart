// Mis visitas (AV-02): en el orden de la ruta que publicó el supervisor, con hora estimada.
import 'package:material_ui/material_ui.dart';

import '../bridge.dart';
import '../theme.dart';
import 'tasks.dart' show openDirections;

class VisitsPage extends StatefulWidget {
  const VisitsPage({super.key});

  @override
  State<VisitsPage> createState() => _VisitsPageState();
}

class _VisitsPageState extends State<VisitsPage> {
  List<Map<String, dynamic>>? _list;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final r = await rpc('app_my_visits');
    if (!mounted) return;
    setState(() => _list = r is List ? r.cast<Map<String, dynamic>>() : (_list ?? []));
  }

  Future<void> _set(Map<String, dynamic> v, String status) async {
    await rpc('app_visit_set_status', {'p_visit': v['id'], 'p_status': status, 'p_notes': null});
    await _load();
  }

  /// Avisa que sale para esta visita: el cliente ve la llegada estimada en su link.
  Future<void> _go(Map<String, dynamic> v) async {
    final r = await rpc('app_visit_en_route', {'p_visit': v['id']});
    if (r == null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No se pudo avisar. Revisá la señal y probá de nuevo.')));
    }
    await _load();
  }

  static String _hhmm(String? iso) {
    final t = DateTime.tryParse(iso ?? '')?.toLocal();
    return t == null ? '—' : '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final list = _list;
    return Scaffold(
      appBar: AppBar(title: const Text('MIS VISITAS')),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          if (list == null)
            const Center(child: Padding(padding: EdgeInsets.all(32), child: CircularProgressIndicator()))
          else if (list.isEmpty)
            const Padding(padding: EdgeInsets.all(32), child: Text('No tenés visitas pendientes.', textAlign: TextAlign.center))
          else
            for (final v in list)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      if (v['route_order'] != null)
                        Padding(padding: const EdgeInsets.only(right: 8), child: CircleAvatar(radius: 14, child: Text('${v['route_order']}'))),
                      Expanded(child: Text((v['client'] as Map?)?['name'] as String? ?? 'Cliente', style: const TextStyle(fontWeight: FontWeight.w600))),
                      Text(v['eta'] != null ? 'llegada ~${_hhmm(v['eta'] as String?)}' : _hhmm(v['scheduled_at'] as String?),
                          style: const TextStyle(color: C.muted)),
                    ]),
                    if ((v['client'] as Map?)?['address'] != null)
                      Text((v['client'] as Map)['address'] as String, style: const TextStyle(color: C.muted)),
                    if (v['window_from'] != null || v['window_to'] != null)
                      Text('Recibe ${v['window_from'] != null ? 'desde ${v['window_from']} ' : ''}${v['window_to'] != null ? 'hasta ${v['window_to']}' : ''}',
                          style: const TextStyle(color: C.muted)),
                    if (v['en_route'] == true && v['status'] == 'scheduled')
                      const Padding(padding: EdgeInsets.only(top: 6), child: StatusChip('En camino', C.online)),
                    const SizedBox(height: 8),
                    Wrap(spacing: 8, children: [
                      if (v['place'] != null)
                        OutlinedButton.icon(
                          icon: const Icon(Icons.directions_rounded, size: 18),
                          label: const Text('Cómo llegar'),
                          onPressed: () => openDirections(((v['place'] as Map)['lat'] as num).toDouble(), ((v['place'] as Map)['lon'] as num).toDouble()),
                        ),
                      if (v['status'] == 'scheduled' && v['en_route'] != true)
                        FilledButton(onPressed: () => _go(v), child: const Text('Voy para allá')),
                      if (v['status'] == 'scheduled')
                        v['en_route'] == true
                            ? FilledButton(onPressed: () => _set(v, 'in_progress'), child: const Text('Llegué'))
                            : OutlinedButton(onPressed: () => _set(v, 'in_progress'), child: const Text('Llegué')),
                      if (v['status'] == 'in_progress')
                        FilledButton(onPressed: () => _set(v, 'done'), child: const Text('Terminar visita')),
                    ]),
                  ]),
                ),
              ),
        ]),
      ),
    );
  }
}
