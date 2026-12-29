// Mapa táctico a pantalla completa: todas mis tareas por prioridad; tocar una muestra su
// tarjeta de despacho y lleva a la ficha.
import 'package:material_ui/material_ui.dart';

import '../field.dart';
import '../theme.dart';
import 'tasks.dart';

class MapPage extends StatefulWidget {
  const MapPage({super.key});

  @override
  State<MapPage> createState() => _MapPageState();
}

class _MapPageState extends State<MapPage> {
  List<Job> _jobs = const [];
  Job? _sel;
  String _filter = 'all';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final j = await loadJobs();
    if (mounted && j != null) setState(() => _jobs = j);
  }

  @override
  Widget build(BuildContext context) {
    final shown = _jobs.where((j) => jobMatches(j, _filter)).toList();
    final me = myPos();
    final sel = _sel;
    return Scaffold(
      appBar: AppBar(title: const Text('MAPA TÁCTICO')),
      body: Stack(children: [
        TacticalMap(jobs: shown, me: me, focus: sel, onTapJob: (j) => setState(() => _sel = j)),
        Positioned(
          left: 12,
          right: 12,
          top: 10,
          child: FilterChips(options: jobFilters, value: _filter, onChanged: (v) => setState(() {
                _filter = v;
                _sel = null;
              })),
        ),
        if (sel != null)
          Positioned(
            left: 12,
            right: 64,
            bottom: 16,
            child: JobCard(
              job: sel,
              me: me,
              onTap: () async {
                await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => TaskPage(job: sel)));
                _load();
              },
            ),
          ),
      ]),
    );
  }
}
