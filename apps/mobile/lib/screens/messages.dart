// Mensajes: conversación con la oficina y avisos para todos (app_messages / app_send_message).
import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../bridge.dart';
import '../theme.dart';

/// Último id visto y último recibido, para el contador de no leídos de la barra inferior.
final lastSeenMessage = ValueNotifier<int>(0);
final latestMessage = ValueNotifier<int>(0);

/// Trae los mensajes; actualiza el último id y, si [read], los marca leídos en el servidor.
Future<List<Map<String, dynamic>>?> loadMessages({bool read = false}) async {
  final r = await rpc('app_messages');
  if (r is! List) return null;
  final list = r.cast<Map<String, dynamic>>();
  var top = 0;
  for (final m in list) {
    final id = (m['id'] as num).toInt();
    if (m['mine'] != true && id > top) top = id;
  }
  latestMessage.value = top;
  if (read && top > 0) {
    lastSeenMessage.value = top;
    unawaited(rpc('app_messages_read', {'p_upto': top}));
  }
  return list;
}

class MessagesScreen extends StatefulWidget {
  const MessagesScreen({super.key});

  @override
  State<MessagesScreen> createState() => _MessagesScreenState();
}

class _MessagesScreenState extends State<MessagesScreen> {
  List<Map<String, dynamic>>? _msgs;
  final _text = TextEditingController();
  final _scroll = ScrollController();
  Timer? _poll;
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _load();
    _poll = Timer.periodic(const Duration(seconds: 15), (_) => _load());
  }

  @override
  void dispose() {
    _poll?.cancel();
    _text.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final m = await loadMessages(read: true);
    if (!mounted || m == null) return;
    final grew = m.length != (_msgs?.length ?? -1);
    setState(() => _msgs = m);
    if (grew) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent);
      });
    }
  }

  Future<void> _send() async {
    final body = _text.text.trim();
    if (body.isEmpty) return;
    setState(() => _sending = true);
    final r = await rpc('app_send_message', {'p_body': body});
    if (!mounted) return;
    setState(() => _sending = false);
    if (r == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No se pudo enviar: revisá la conexión.')));
      return;
    }
    _text.clear();
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final msgs = _msgs;
    return Column(children: [
      Expanded(
        child: msgs == null
            ? const Center(child: CircularProgressIndicator())
            : msgs.isEmpty
                ? const Center(child: Text('Sin mensajes todavía.', style: TextStyle(color: C.muted)))
                : ListView.builder(
                    controller: _scroll,
                    padding: const EdgeInsets.all(16),
                    itemCount: msgs.length,
                    itemBuilder: (_, i) => _Bubble(msgs[i]),
                  ),
      ),
      Container(
        padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
        decoration: const BoxDecoration(color: C.surface, border: Border(top: BorderSide(color: C.line))),
        child: Row(children: [
          Expanded(
            child: TextField(
              controller: _text,
              minLines: 1,
              maxLines: 4,
              maxLength: 2000,
              decoration: const InputDecoration(hintText: 'Escribí a la oficina…', counterText: '', isDense: true),
            ),
          ),
          const SizedBox(width: 8),
          IconButton.filled(onPressed: _sending ? null : _send, icon: const Icon(Icons.send_rounded), tooltip: 'Enviar'),
        ]),
      ),
    ]);
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble(this.m);

  final Map<String, dynamic> m;

  @override
  Widget build(BuildContext context) {
    final mine = m['mine'] == true;
    final broadcast = m['broadcast'] == true;
    final ts = DateTime.tryParse(m['ts'] as String? ?? '')?.toLocal();
    final color = broadcast ? C.recent : mine ? C.accent : C.lineStrong;
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .78),
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
        decoration: BoxDecoration(
          color: mine ? C.accent.withValues(alpha: .12) : C.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withValues(alpha: .6)),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (broadcast)
            const Text('AVISO A TODOS', style: TextStyle(fontFamily: hud, color: C.recent, fontWeight: FontWeight.w700, letterSpacing: .8)),
          if (!mine && !broadcast)
            const Text('OFICINA', style: TextStyle(fontFamily: hud, color: C.muted, fontWeight: FontWeight.w700, letterSpacing: .8)),
          Text(m['body'] as String? ?? '', style: const TextStyle(fontSize: 15)),
          if (ts != null)
            Align(
              alignment: Alignment.bottomRight,
              child: Text('${ddmm(ts)} ${hhmm(ts)}', style: const TextStyle(color: C.faint, fontSize: 11)),
            ),
        ]),
      ),
    );
  }
}
