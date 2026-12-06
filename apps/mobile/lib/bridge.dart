// Puente UI ↔ servicio en primer plano. La UI no tiene sesión propia: todo lo que
// necesita del servidor lo pide al servicio (dueño único del token).
import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';

/// Último estado que publicó el servicio (null = todavía no respondió).
final svc = ValueNotifier<Map<String, dynamic>?>(null);
final svcError = ValueNotifier<String?>(null);

final _calls = <int, Completer<Object?>>{};
int _seq = 0;

void send(Map<String, Object?> cmd) => FlutterForegroundTask.sendDataToTask(jsonEncode(cmd));

void onTaskData(Object data) {
  final m = jsonDecode(data as String) as Map<String, dynamic>;
  if (m.containsKey('rpc_id')) {
    _calls.remove(m['rpc_id'])?.complete(m['result']);
  } else if (m['error'] != null) {
    svcError.value = m['error'] as String;
  } else {
    svc.value = m;
  }
}

/// RPC de Supabase vía el servicio. null = sin red o error del servidor.
Future<Object?> rpc(String fn, [Map<String, Object?> args = const {}]) {
  final id = ++_seq;
  final c = Completer<Object?>();
  _calls[id] = c;
  send({'cmd': 'rpc', 'id': id, 'fn': fn, 'args': args});
  return c.future.timeout(const Duration(seconds: 25), onTimeout: () {
    _calls.remove(id);
    return null;
  });
}
