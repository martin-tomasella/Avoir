// Rondas (AV-04): marcar cada punto con QR o NFC. El servidor valida el tag y la distancia.
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:nfc_manager/nfc_manager.dart';
import 'package:nfc_manager/ndef_record.dart';
import 'package:nfc_manager/nfc_manager_android.dart';

import '../bridge.dart';
import '../field.dart';
import '../theme.dart';

class PatrolsPage extends StatefulWidget {
  const PatrolsPage({super.key});

  @override
  State<PatrolsPage> createState() => _PatrolsPageState();
}

class _PatrolsPageState extends State<PatrolsPage> {
  List<Map<String, dynamic>>? _list;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final r = await rpc('app_patrols');
    if (!mounted) return;
    setState(() => _list = r is List ? r.cast<Map<String, dynamic>>() : (_list ?? []));
  }

  @override
  Widget build(BuildContext context) {
    final list = _list;
    return Scaffold(
      appBar: AppBar(title: const Text('RONDAS')),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          if (list == null)
            const Center(child: Padding(padding: EdgeInsets.all(32), child: CircularProgressIndicator()))
          else if (list.isEmpty)
            const Padding(padding: EdgeInsets.all(32), child: Text('No tenés rondas asignadas.', textAlign: TextAlign.center))
          else
            for (final p in list)
              Card(
                child: ListTile(
                  leading: Icon(p['open_run'] != null ? Icons.directions_walk_rounded : Icons.route_rounded,
                      color: p['open_run'] != null ? C.online : C.accent),
                  title: Text(p['name'] as String? ?? 'Ronda'),
                  subtitle: Text('${(p['points'] as List?)?.length ?? 0} puntos · cada ${p['frequency_min']} min'
                      '${p['open_run'] != null ? ' · en curso' : ''}', style: const TextStyle(color: C.muted)),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () async {
                    await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => PatrolRunPage(patrol: p)));
                    _load();
                  },
                ),
              ),
        ]),
      ),
    );
  }
}

class PatrolRunPage extends StatefulWidget {
  const PatrolRunPage({super.key, required this.patrol});

  final Map<String, dynamic> patrol;

  @override
  State<PatrolRunPage> createState() => _PatrolRunPageState();
}

class _PatrolRunPageState extends State<PatrolRunPage> {
  String? _run;
  final _checked = <String>{};
  String? _msg;

  List<Map<String, dynamic>> get _points => ((widget.patrol['points'] as List?) ?? const []).cast<Map<String, dynamic>>();

  @override
  void initState() {
    super.initState();
    final open = widget.patrol['open_run'] as Map?;
    if (open != null) {
      _run = open['id'] as String?;
      _checked.addAll(((open['checked'] as List?) ?? const []).map((e) => e.toString()));
    }
  }

  Future<void> _start() async {
    final r = await rpc('app_patrol_start', {'p_patrol': widget.patrol['id']});
    if (!mounted) return;
    setState(() => r is String ? _run = r : _msg = 'Sin conexión: no se pudo iniciar');
  }

  Future<void> _mark(Map<String, dynamic> pt, String method, String? tag) async {
    if (tag == null) return;
    final me = myPos();
    final r = await rpc('app_patrol_check', {
      'p_run': _run, 'p_point': pt['id'], 'p_method': method, 'p_tag': tag,
      'p_lat': me?.latitude, 'p_lon': me?.longitude,
    });
    if (!mounted) return;
    setState(() {
      if (r is Map && r['ok'] == true) {
        _checked.add(pt['id'] as String);
        _msg = '${pt['name']} marcado ✓${(r['remaining'] as num? ?? 0) == 0 ? ' · ronda completa' : ''}';
      } else {
        _msg = r is Map ? (r['reason'] as String? ?? 'No se pudo marcar') : 'Sin conexión: probá de nuevo';
      }
    });
  }

  /// Novedad sobre un punto ya marcado ("portón abierto", "luz quemada").
  Future<void> _note(Map<String, dynamic> pt) async {
    final c = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Novedad en ${pt['name']}'),
        content: TextField(controller: c, autofocus: true, minLines: 2, maxLines: 5, maxLength: 1000),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('Guardar')),
        ],
      ),
    );
    if (text == null || text.isEmpty) return;
    final r = await rpc('app_patrol_note', {'p_run': _run, 'p_point': pt['id'], 'p_note': text});
    if (mounted) setState(() => _msg = r is Map && r['ok'] == true ? 'Novedad guardada' : 'No se guardó la novedad: probá de nuevo');
  }

  Future<String?> _scanQr() => Navigator.push<String>(context, MaterialPageRoute(builder: (_) => const _QrPage()));

  Future<String?> _readNfc() async {
    if (await NfcManager.instance.checkAvailability() != NfcAvailability.enabled) {
      if (mounted) setState(() => _msg = 'Este teléfono no tiene NFC o está apagado');
      return null;
    }
    if (mounted) setState(() => _msg = 'Acercá el teléfono al tag…');
    String? out;
    await NfcManager.instance.startSession(pollingOptions: NfcPollingOption.values.toSet(), onDiscovered: (tag) async {
      out = nfcCode(tag);
      await NfcManager.instance.stopSession();
    });
    for (var i = 0; i < 60 && out == null; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
    if (out == null) await NfcManager.instance.stopSession();
    return out;
  }

  Future<void> _finish() async {
    final r = await rpc('app_patrol_finish', {'p_run': _run});
    if (!mounted) return;
    if (r is Map && r['ok'] == true) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text((widget.patrol['name'] as String? ?? 'Ronda').toUpperCase())),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        if (_msg != null) Padding(padding: const EdgeInsets.only(bottom: 12), child: StatusChip(_msg!, C.accent)),
        if (_run == null)
          FilledButton.icon(icon: const Icon(Icons.play_arrow_rounded), label: const Text('Iniciar ronda'), onPressed: _start)
        else ...[
          for (final (i, pt) in _points.indexed)
            Card(
              child: ListTile(
                leading: CircleAvatar(
                  backgroundColor: _checked.contains(pt['id']) ? C.online : C.surface3,
                  child: _checked.contains(pt['id']) ? const Icon(Icons.check_rounded) : Text('${i + 1}'),
                ),
                title: Text(pt['name'] as String? ?? 'Punto'),
                subtitle: pt['has_tag'] == true ? null : const Text('Sin tag asignado', style: TextStyle(color: C.alarm)),
                trailing: _checked.contains(pt['id'])
                    ? IconButton(tooltip: 'Agregar novedad', icon: const Icon(Icons.note_add_outlined), onPressed: () => _note(pt))
                    : Row(mainAxisSize: MainAxisSize.min, children: [
                        IconButton(tooltip: 'Escanear QR', icon: const Icon(Icons.qr_code_scanner_rounded),
                            onPressed: () async => _mark(pt, 'qr', await _scanQr())),
                        IconButton(tooltip: 'Leer NFC', icon: const Icon(Icons.nfc_rounded),
                            onPressed: () async => _mark(pt, 'nfc', await _readNfc())),
                      ]),
              ),
            ),
          const SizedBox(height: 12),
          OutlinedButton(onPressed: _finish, child: Text(_checked.length == _points.length ? 'Cerrar' : 'Terminar (faltan puntos)')),
        ],
      ]),
    );
  }
}

/// Código del tag NFC: el texto NDEF ("avoir:cp:…") si lo tiene; si no, el UID del chip en hexa.
String? nfcCode(NfcTag tag) {
  final ndef = NdefAndroid.from(tag);
  for (final r in ndef?.cachedNdefMessage?.records ?? const <NdefRecord>[]) {
    final t = textRecord(r.typeNameFormat == TypeNameFormat.wellKnown, r.type, r.payload);
    if (t != null) return t;
  }
  final id = NfcTagAndroid.from(tag)?.id;
  return id == null || id.isEmpty ? null : hexId(id);
}

/// Texto de un registro NDEF "T" (byte de estado con el largo del idioma, idioma, texto).
String? textRecord(bool wellKnown, List<int> type, List<int> payload) {
  if (!wellKnown || type.length != 1 || type.first != 0x54 || payload.isEmpty) return null;
  final lang = payload.first & 0x3f;
  return payload.length > 1 + lang ? utf8.decode(payload.sublist(1 + lang)) : null;
}

String hexId(List<int> id) => id.map((b) => b.toRadixString(16).padLeft(2, '0')).join().toUpperCase();

class _QrPage extends StatelessWidget {
  const _QrPage();

  @override
  Widget build(BuildContext context) {
    var done = false;
    return Scaffold(
      appBar: AppBar(title: const Text('ESCANEÁ EL QR DEL PUNTO')),
      body: MobileScanner(onDetect: (capture) {
        final v = capture.barcodes.firstOrNull?.rawValue;
        if (v == null || done) return;
        done = true;
        Navigator.pop(context, v);
      }),
    );
  }
}
