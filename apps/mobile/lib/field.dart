// Tareas del agente (app_my_tasks) y mapa táctico: tareas por prioridad, mi posición
// y la línea hacia la próxima, con el zoom ajustado para verlas todas.
import 'dart:math';

import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import 'bridge.dart';
import 'theme.dart';

class Job {
  Job(this.raw);

  final Map<String, dynamic> raw;

  String get id => raw['id'] as String;
  String get ticket => '#${(raw['number'] ?? 0).toString().padLeft(4, '0')}';
  String get title => raw['title'] as String? ?? 'Tarea';
  String? get type => raw['type'] as String?;
  String get priority => raw['priority'] as String? ?? 'normal';
  String get status => raw['status'] as String? ?? 'pending';
  Color get color => priorityColor(priority);
  Color get typeColor => hexColor(raw['type_color'] as String?, color);
  IconData get icon => typeIcon(raw['type_icon'] as String?);
  DateTime? get when => DateTime.tryParse(raw['scheduled_at'] as String? ?? '')?.toLocal();
  Map<String, dynamic>? get place => raw['place'] as Map<String, dynamic>?;
  LatLng? get at => place == null ? null : LatLng((place!['lat'] as num).toDouble(), (place!['lon'] as num).toDouble());
  bool get inProgress => status == 'in_progress' || status == 'paused';
}

/// Tareas activas del agente, ya ordenadas por prioridad. null = sin red.
Future<List<Job>?> loadJobs() async {
  final r = await rpc('app_my_tasks');
  return r is List ? [for (final t in r.cast<Map<String, dynamic>>()) Job(t)] : null;
}

/// Mi última posición conocida (la publica el servicio).
LatLng? myPos() {
  final m = svc.value?['me'] as Map?;
  return m == null ? null : LatLng((m['lat'] as num).toDouble(), (m['lon'] as num).toDouble());
}

const _dist = Distance();

/// "2,3 km · ≈ 8 min" (ETA urbana estimada a 25 km/h).
String? distanceLabel(LatLng? me, LatLng? to) {
  if (me == null || to == null) return null;
  final km = _dist.as(LengthUnit.Meter, me, to) / 1000;
  final min = max(1, (km / 25 * 60).round());
  final d = km < 1 ? '${(km * 1000).round()} m' : '${km.toStringAsFixed(1).replaceAll('.', ',')} km';
  return '$d · ≈ $min min';
}

class TacticalMap extends StatefulWidget {
  const TacticalMap({super.key, required this.jobs, this.me, this.focus, this.onTapJob, this.height, this.label, this.onExpand});

  final List<Job> jobs;
  final LatLng? me;
  final Job? focus; // la línea va hacia esta tarea (si no, hacia la de mayor prioridad)
  final ValueChanged<Job>? onTapJob;
  final double? height;
  final String? label;
  final VoidCallback? onExpand;

  @override
  State<TacticalMap> createState() => _TacticalMapState();
}

class _TacticalMapState extends State<TacticalMap> with SingleTickerProviderStateMixin {
  final _map = MapController();
  late final AnimationController _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600))
    ..repeat();

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  List<LatLng> get _points => [
        for (final j in widget.jobs)
          if (j.at != null) j.at!,
        if (widget.me != null) widget.me!,
      ];

  CameraFit? _fit() {
    final p = _points;
    if (p.isEmpty) return null;
    if (p.length == 1) return CameraFit.coordinates(coordinates: [p.first, p.first], maxZoom: 15);
    return CameraFit.coordinates(coordinates: p, padding: const EdgeInsets.all(48), maxZoom: 16);
  }

  void _recenter() {
    final f = _fit();
    if (f != null) _map.fitCamera(f);
  }

  @override
  void didUpdateWidget(TacticalMap old) {
    super.didUpdateWidget(old);
    if (old.jobs.length != widget.jobs.length || (old.me == null) != (widget.me == null)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        try {
          _recenter();
        } catch (_) {/* mapa todavía sin dibujar */}
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final target = widget.focus ?? widget.jobs.where((j) => j.at != null).firstOrNull;
    final map = FlutterMap(
      mapController: _map,
      options: MapOptions(
        initialCenter: widget.me ?? const LatLng(-34.6037, -58.3816),
        initialZoom: 13,
        initialCameraFit: _fit(),
        backgroundColor: C.bg,
      ),
      children: [
        TileLayer(
          urlTemplate: 'https://{s}.basemaps.cartocdn.com/dark_all/{z}/{x}/{y}{r}.png',
          subdomains: const ['a', 'b', 'c', 'd'],
          retinaMode: RetinaMode.isHighDensity(context),
          userAgentPackageName: 'ar.avoir.campo',
        ),
        if (widget.me != null && target?.at != null)
          PolylineLayer(polylines: [
            Polyline(points: [widget.me!, target!.at!], strokeWidth: 3, color: target.color.withValues(alpha: .85)),
          ]),
        MarkerLayer(markers: [
          for (final j in widget.jobs)
            if (j.at != null)
              Marker(
                point: j.at!,
                width: 64,
                height: 64,
                child: GestureDetector(
                  onTap: widget.onTapJob == null ? null : () => widget.onTapJob!(j),
                  child: AnimatedBuilder(
                    animation: _pulse,
                    builder: (context, _) =>
                        _JobMarker(job: j, pulse: j.priority == 'critical' || j.priority == 'high' ? _pulse.value : null),
                  ),
                ),
              ),
          if (widget.me != null)
            Marker(
              point: widget.me!,
              width: 30,
              height: 30,
              child: Container(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: C.accent,
                  border: Border.all(color: C.bg, width: 3),
                  boxShadow: [BoxShadow(color: C.accent.withValues(alpha: .7), blurRadius: 14, spreadRadius: 2)],
                ),
              ),
            ),
        ]),
      ],
    );
    final r = BorderRadius.circular(widget.height == null ? 0 : 12);
    return ClipRRect(
      borderRadius: r,
      child: SizedBox(
        height: widget.height,
        child: Stack(children: [
          map,
          // viñeta y marco para el look "consola"
          IgnorePointer(
            child: Container(
              decoration: BoxDecoration(
                border: widget.height == null ? null : Border.all(color: C.line),
                borderRadius: r,
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [C.bg.withValues(alpha: .35), Colors.transparent, Colors.transparent, C.bg.withValues(alpha: .55)],
                  stops: const [0, .18, .7, 1],
                ),
              ),
            ),
          ),
          if (widget.label != null)
            Positioned(left: 10, bottom: 10, child: StatusChip(widget.label!, C.accent, icon: Icons.radar_rounded)),
          Positioned(
            right: 10,
            bottom: 10,
            child: Column(children: [
              if (widget.onExpand != null) ...[
                _MapButton(icon: Icons.open_in_full_rounded, tooltip: 'Pantalla completa', onTap: widget.onExpand!),
                const SizedBox(height: 8),
              ],
              _MapButton(icon: Icons.my_location_rounded, tooltip: 'Ver todo', onTap: _recenter),
            ]),
          ),
          const Positioned(
            right: 8,
            top: 6,
            child: Text('© OpenStreetMap © CARTO', style: TextStyle(color: C.faint, fontSize: 9.5)),
          ),
        ]),
      ),
    );
  }
}

class _JobMarker extends StatelessWidget {
  const _JobMarker({required this.job, this.pulse});

  final Job job;
  final double? pulse;

  @override
  Widget build(BuildContext context) {
    final c = job.color;
    final p = pulse;
    return Stack(alignment: Alignment.center, children: [
      if (p != null)
        Container(
          width: 22 + 40 * p,
          height: 22 + 40 * p,
          decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: c.withValues(alpha: 1 - p), width: 2)),
        ),
      Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: C.bg,
          border: Border.all(color: c, width: 2.5),
          boxShadow: [BoxShadow(color: c.withValues(alpha: .6), blurRadius: 12)],
        ),
        child: Icon(job.icon, size: 18, color: c),
      ),
    ]);
  }
}

class _MapButton extends StatelessWidget {
  const _MapButton({required this.icon, required this.tooltip, required this.onTap});

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
        message: tooltip,
        child: Material(
          color: C.surface.withValues(alpha: .9),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8), side: const BorderSide(color: C.lineStrong)),
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: onTap,
            child: SizedBox(width: 40, height: 40, child: Icon(icon, size: 19, color: C.text)),
          ),
        ),
      );
}

/// Tarjeta de despacho: borde por prioridad, ticket + tipología, título, distancia y estado.
class JobCard extends StatelessWidget {
  const JobCard({super.key, required this.job, this.me, this.onTap});

  final Job job;
  final LatLng? me;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final dist = distanceLabel(me, job.at);
    final when = job.when;
    return AccentCard(
      color: job.color,
      onTap: onTap,
      child: Row(children: [
        Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: job.typeColor.withValues(alpha: .13),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: job.typeColor.withValues(alpha: .5)),
          ),
          child: Icon(job.icon, color: job.typeColor, size: 22),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${job.ticket} · ${(job.type ?? 'Tarea').toUpperCase()}',
                style: TextStyle(fontFamily: hud, color: job.typeColor, fontSize: 14, fontWeight: FontWeight.w700, letterSpacing: .8)),
            const SizedBox(height: 2),
            Text(job.title,
                maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            Wrap(spacing: 12, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
              StatusChip(job.inProgress ? 'En curso' : priorityLabel[job.priority] ?? job.priority,
                  job.inProgress ? C.online : job.color),
              if (dist != null) _inline(Icons.near_me_rounded, dist),
              if (dist == null && when != null) _inline(Icons.schedule_rounded, '${ddmm(when)} ${hhmm(when)}'),
            ]),
          ]),
        ),
        const Icon(Icons.chevron_right_rounded, color: C.faint),
      ]),
    );
  }
}

Widget _inline(IconData i, String t) => Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(i, size: 14, color: C.muted),
      const SizedBox(width: 4),
      Text(t, style: const TextStyle(color: C.muted, fontSize: 13)),
    ]);

/// Filtros de despacho y el predicado de cada uno.
List<(String, String, Color)> get jobFilters => [
  ('all', 'Todas', C.accent),
  ('critical', 'Críticas', C.alarm),
  ('progress', 'En curso', C.online),
  ('pending', 'Pendientes', C.recent),
];

bool jobMatches(Job j, String f) => switch (f) {
      'critical' => j.priority == 'critical' || j.priority == 'high',
      'progress' => j.inProgress,
      'pending' => !j.inProgress,
      _ => true,
    };
