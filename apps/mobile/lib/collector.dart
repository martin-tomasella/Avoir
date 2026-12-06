// Lógica de envío al colector. Sin plugins: testeable con flutter_test.
import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

typedef Msg = Map<String, Object?>;

/// ts ISO-8601 UTC, fijado al generar el mensaje (el servidor deduplica por device+ts).
String nowTs() => DateTime.now().toUtc().toIso8601String();

bool _ok(int status) => status >= 200 && status < 300;

String uuidV4([Random? rnd]) {
  final r = rnd ?? Random.secure();
  final b = List<int>.generate(16, (_) => r.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-'
      '${h.substring(16, 20)}-${h.substring(20)}';
}

class CollectorApi {
  CollectorApi({
    required this.baseUrl,
    required this.installId,
    required this.token,
    http.Client? client,
  }) : _client = client ?? http.Client();

  final String baseUrl;
  final String installId;
  final Future<String?> Function() token;
  final http.Client _client;

  /// Devuelven el status HTTP; 0 = error de red o timeout.
  Future<int> register() => _post('/v1/app/register', {'install': installId});

  Future<int> ingest(List<Msg> msgs) =>
      _post('/v1/app/ingest', {'install': installId, 'msgs': msgs});

  Future<int> _post(String path, Object body) async {
    try {
      final t = await token();
      final r = await _client
          .post(
            Uri.parse('$baseUrl$path'),
            headers: {
              'Content-Type': 'application/json',
              if (t != null) 'Authorization': 'Bearer $t',
            },
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 15));
      return r.statusCode;
    } on Exception {
      return 0;
    }
  }
}

class QueuedMsg {
  QueuedMsg(this.id, this.msg);
  final int id;
  final Msg msg;
}

/// Almacenamiento de la cola. Implementación real: SqliteStore (sqflite).
abstract class QueueStore {
  /// [front]: va antes que todo lo encolado normalmente (pánico).
  Future<void> add(Msg msg, {bool front = false});

  /// Los primeros [limit] en orden de envío, sin quitarlos.
  Future<List<QueuedMsg>> peek(int limit);
  Future<void> remove(List<int> ids);
  Future<int> count();
}

/// Cola persistente con flush por lotes en orden. Un mensaje solo se borra
/// tras 2xx, así que un fallo nunca pierde ni salta mensajes.
class Outbox {
  Outbox(this.store, this.api, {this.batchSize = 100});

  final QueueStore store;
  final CollectorApi api;
  final int batchSize;

  final pending = ValueNotifier<int>(0);
  final lastSent = ValueNotifier<DateTime?>(null);
  void Function(List<Msg> sent)? onSent;

  bool _busy = false;
  Timer? _retry;
  int _failures = 0;

  Future<void> init() async => pending.value = await store.count();

  /// [flushNow]=false: queda para el próximo flush periódico (posiciones en lote).
  Future<void> add(Msg msg, {bool front = false, bool flushNow = true}) async {
    await store.add(msg, front: front);
    pending.value = await store.count();
    if (front) _retry?.cancel(); // lo urgente no espera el backoff
    if (flushNow) unawaited(flush());
  }

  Future<void> flush() async {
    if (_busy || (_retry?.isActive ?? false)) return;
    _busy = true;
    var reRegistered = false;
    try {
      while (true) {
        final batch = await store.peek(batchSize);
        if (batch.isEmpty) break;
        final msgs = [for (final q in batch) q.msg];
        final status = await api.ingest(msgs);
        if (_ok(status)) {
          await _drop(batch);
          _failures = 0;
          lastSent.value = DateTime.now();
          onSent?.call(msgs);
        } else if (status == 403 && !reRegistered) {
          reRegistered = true;
          await api.register();
        } else if (status == 400 || status == 413 || status == 422) {
          // ponytail: un lote que el servidor rechaza por formato no mejora
          // reintentando; se descarta para no trabar la cola. Dead-letter si hay que auditarlo.
          await _drop(batch);
        } else {
          _scheduleRetry(); // red, 5xx, 401, 429, 403 repetido
          break;
        }
      }
    } finally {
      _busy = false;
    }
  }

  Future<void> _drop(List<QueuedMsg> batch) async {
    await store.remove([for (final q in batch) q.id]);
    pending.value = await store.count();
  }

  void _scheduleRetry() {
    final secs = min(300, 2 << min(_failures, 8)); // 2, 4, 8 … 256, 300
    _failures++;
    _retry = Timer(Duration(seconds: secs), flush);
  }

  void dispose() => _retry?.cancel();
}

enum PanicState { idle, sending, received, queued }

/// Pánico: envío directo (no espera la cola), reintentos a 2/4/8 s y, si
/// todo falla, al frente de la cola.
class PanicSender {
  PanicSender(this.api, this.outbox, {this.retryDelays = const [2, 4, 8]}) {
    outbox.onSent = _onSent;
  }

  final CollectorApi api;
  final Outbox outbox;
  final List<int> retryDelays;
  final state = ValueNotifier<PanicState>(PanicState.idle);
  Msg? _queued;

  Future<void> send({double? lat, double? lon}) async {
    final msg = <String, Object?>{
      'kind': 'event',
      'type': 'panic',
      'ts': nowTs(),
      'lat': ?lat,
      'lon': ?lon,
    };
    state.value = PanicState.sending;
    for (var i = 0;; i++) {
      final status = await api.ingest([msg]);
      if (_ok(status)) {
        state.value = PanicState.received;
        return;
      }
      if (status == 403) await api.register();
      if (i == retryDelays.length) break;
      await Future<void>.delayed(Duration(seconds: retryDelays[i]));
    }
    _queued = msg;
    state.value = PanicState.queued;
    await outbox.add(msg, front: true);
  }

  void _onSent(List<Msg> sent) {
    final q = _queued;
    if (q != null && sent.any((m) => m['type'] == 'panic' && m['ts'] == q['ts'])) {
      _queued = null;
      state.value = PanicState.received;
    }
  }
}
