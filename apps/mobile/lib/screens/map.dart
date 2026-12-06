// Mapa: mi posición y los lugares de mis tareas. Mismo mapa base que la web (OpenStreetMap).
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../bridge.dart';
import '../theme.dart';
import 'tasks.dart';

class MapScreen extends StatefulWidget {
  const MapScreen({super.key});

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  final _map = MapController();
  LatLng? _me;
  List<Map<String, dynamic>> _places = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final p = await Geolocator.getLastKnownPosition() ??
          await Geolocator.getCurrentPosition().timeout(const Duration(seconds: 15));
      if (mounted) {
        setState(() => _me = LatLng(p.latitude, p.longitude));
        _map.move(_me!, 16);
      }
    } catch (_) {
      // sin fix (o mapa aún sin dibujar): queda el centro por defecto
    }
    final r = await rpc('app_my_tasks');
    if (mounted && r is List) {
      setState(() => _places = [
            for (final t in r.cast<Map<String, dynamic>>())
              if (t['place'] != null) {'title': t['title'], ...(t['place'] as Map<String, dynamic>)},
          ]);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Stack(children: [
      FlutterMap(
        mapController: _map,
        options: MapOptions(initialCenter: _me ?? const LatLng(-34.6037, -58.3816), initialZoom: 13),
        children: [
          TileLayer(
            urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
            userAgentPackageName: 'ar.avoir.campo',
          ),
          MarkerLayer(markers: [
            for (final p in _places)
              Marker(
                point: LatLng((p['lat'] as num).toDouble(), (p['lon'] as num).toDouble()),
                width: 44,
                height: 44,
                child: GestureDetector(
                  onTap: () => _placeSheet(p),
                  child: const Icon(Icons.location_on_rounded, color: C.recent, size: 40),
                ),
              ),
            if (_me != null)
              Marker(
                point: _me!,
                width: 26,
                height: 26,
                child: Container(
                  decoration: BoxDecoration(
                    color: C.accent,
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 3),
                    boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 6)],
                  ),
                ),
              ),
          ]),
        ],
      ),
      const Positioned(
        left: 8,
        bottom: 6,
        child: Text('© OpenStreetMap', style: TextStyle(color: Colors.black87, fontSize: 11)),
      ),
      Positioned(
        right: 16,
        bottom: 16,
        child: FloatingActionButton(
          backgroundColor: C.surface,
          foregroundColor: C.accent,
          tooltip: 'Centrar en mi ubicación',
          onPressed: _load,
          child: const Icon(Icons.my_location_rounded),
        ),
      ),
    ]);
  }

  void _placeSheet(Map<String, dynamic> p) => showModalBottomSheet<void>(
        context: context,
        builder: (ctx) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(p['title'] as String? ?? 'Tarea', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
              Text(p['name'] as String? ?? '', style: const TextStyle(color: C.muted)),
              const SizedBox(height: 16),
              FilledButton.icon(
                icon: const Icon(Icons.directions_rounded),
                label: const Text('Cómo llegar'),
                onPressed: () => openDirections((p['lat'] as num).toDouble(), (p['lon'] as num).toDouble()),
              ),
            ]),
          ),
        ),
      );
}
