import 'dart:convert';

import 'package:avoir_campo/collector.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// Misma semántica que SqliteStore: orden prio DESC, id ASC.
class MemoryStore implements QueueStore {
  final _rows = <(int, int, Msg)>[];
  final _sent = <(int, int, Msg)>[];
  final _markers = <String>{};
  int _next = 0;

  @override
  Future<void> add(Msg msg, {bool front = false}) async => _rows.add((_next++, front ? 1 : 0, msg));

  @override
  Future<List<QueuedMsg>> peek(int limit) async {
    final s = [..._rows]..sort((a, b) => a.$2 != b.$2 ? b.$2 - a.$2 : a.$1 - b.$1);
    return [for (final r in s.take(limit)) QueuedMsg(r.$1, r.$3)];
  }

  @override
  Future<void> remove(List<int> ids) async => _rows.removeWhere((r) => ids.contains(r.$1));

  @override
  Future<void> markSent(List<int> ids) async {
    _sent.addAll(_rows.where((r) => ids.contains(r.$1)));
    await remove(ids);
  }

  @override
  Future<void> keepSent(Msg msg) async => _sent.add((_next++, 1, msg));

  @override
  Future<void> requeue(String marker) async {
    if (!_markers.add(marker)) return;
    _rows.addAll(_sent);
    _sent.clear();
  }

  @override
  Future<void> forgetSent() async => _sent.clear();

  @override
  Future<int> count() async => _rows.length;
}

/// Colector falso: registra cada request y responde con [status].
class FakeServer {
  final calls = <(String, Map<String, dynamic>, String?)>[];
  int Function(String path, int n) status = (_, _) => 200;
  String body = '{}';

  late final client = MockClient((req) async {
    calls.add((req.url.path, jsonDecode(req.body) as Map<String, dynamic>, req.headers['Authorization']));
    final n = calls.where((c) => c.$1 == req.url.path).length;
    return http.Response(body, status(req.url.path, n));
  });

  List<List<dynamic>> get ingests => [
        for (final c in calls)
          if (c.$1 == '/v1/app/ingest') c.$2['msgs'] as List<dynamic>,
      ];

  CollectorApi api() => CollectorApi(
        baseUrl: 'https://colector.test',
        installId: 'install-1',
        token: () async => 'tok',
        client: client,
      );
}

Msg pos(int i) => {'kind': 'position', 'ts': 't$i', 'lat': 0, 'lon': 0, 'seq': i};

Future<void> fill(QueueStore s, int n) async {
  for (var i = 0; i < n; i++) {
    await s.add(pos(i));
  }
}

List<Object?> seqs(Iterable<List<dynamic>> batches) =>
    [for (final b in batches) for (final m in b) (m as Map)['seq']];

void main() {
  group('Outbox', () {
    test('envía en orden, en lotes de ≤100, con install y Authorization', () async {
      final server = FakeServer();
      final store = MemoryStore();
      await fill(store, 250);
      final outbox = Outbox(store, server.api());

      await outbox.flush();

      expect(server.ingests.map((b) => b.length), [100, 100, 50]);
      expect(seqs(server.ingests), List.generate(250, (i) => i));
      expect(server.calls.first.$2['install'], 'install-1');
      expect(server.calls.first.$3, 'Bearer tok');
      expect(await store.count(), 0);
      expect(outbox.pending.value, 0);
    });

    test('tras restaurar el servidor, reenvía lo guardado una sola vez por marca', () async {
      final server = FakeServer();
      final store = MemoryStore();
      await fill(store, 150);
      final outbox = Outbox(store, server.api());
      await outbox.flush();
      expect(server.ingests.length, 2);

      server.body = '{"received":1,"resend":"restauracion-1"}';
      await store.add(pos(150));
      await outbox.flush();
      expect(seqs(server.ingests.skip(2)), [150, ...List.generate(151, (i) => i)]);
      expect(outbox.pending.value, 0);

      await store.add(pos(151));
      await outbox.flush();
      expect(seqs(server.ingests.skip(5)), [151]); // misma marca: no repite
    });

    test('al cambiar de usuario no se reenvía lo del anterior', () async {
      final server = FakeServer();
      final store = MemoryStore();
      await fill(store, 5);
      final outbox = Outbox(store, server.api());
      await outbox.flush();
      await store.forgetSent();
      server.body = '{"resend":"r"}';
      await store.add(pos(5));
      await outbox.flush();
      expect(seqs(server.ingests.skip(1)), [5, 5]); // lo propio sí, una vez
    });

    test('5xx: no borra, reintenta con backoff y no duplica', () {
      fakeAsync((async) {
        final server = FakeServer()..status = (path, n) => n == 1 ? 503 : 200;
        final store = MemoryStore();
        fill(store, 150);
        async.flushMicrotasks();
        final outbox = Outbox(store, server.api());

        outbox.flush();
        async.flushMicrotasks();
        expect(server.ingests.length, 1);
        expect(store.peek(1000).then((q) => q.length), completion(150));

        async.elapse(const Duration(milliseconds: 1999));
        expect(server.ingests.length, 1);
        async.elapse(const Duration(milliseconds: 1));
        expect(server.ingests.length, 3);

        final delivered = seqs(server.ingests.skip(1));
        expect(delivered, List.generate(150, (i) => i)); // cada uno exactamente una vez
        expect(server.ingests[0], server.ingests[1]); // reintenta el mismo lote
        store.count().then((c) => expect(c, 0));
        async.flushMicrotasks();
      });
    });

    test('backoff crece 2, 4, 8 s mientras siga fallando', () {
      fakeAsync((async) {
        final server = FakeServer()..status = (_, _) => 500;
        final store = MemoryStore();
        fill(store, 1);
        async.flushMicrotasks();
        Outbox(store, server.api()).flush();
        async.flushMicrotasks();
        for (final (at, n) in [(2, 2), (6, 3), (14, 4)]) {
          async.elapse(Duration(seconds: at) - async.elapsed - const Duration(milliseconds: 1));
          expect(server.ingests.length, n - 1, reason: 't=${at}s-1ms');
          async.elapse(const Duration(milliseconds: 1));
          expect(server.ingests.length, n, reason: 't=${at}s');
        }
      });
    });

    test('403 → register una vez y reintenta', () async {
      final server = FakeServer()..status = (path, n) => path == '/v1/app/ingest' && n == 1 ? 403 : 200;
      final store = MemoryStore();
      await fill(store, 3);

      await Outbox(store, server.api()).flush();

      expect(server.calls.map((c) => c.$1), ['/v1/app/ingest', '/v1/app/register', '/v1/app/ingest']);
      expect(server.calls[1].$2, {'install': 'install-1'});
      expect(await store.count(), 0);
    });
  });

  group('PanicSender', () {
    bool isDirectPanic(List<dynamic> b) => b.length == 1 && (b.single as Map)['type'] == 'panic';

    test('200 → Recibido, sin pasar por la cola', () async {
      final server = FakeServer();
      final store = MemoryStore();
      final panic = PanicSender(server.api(), Outbox(store, server.api()));

      await panic.send(lat: -34.6, lon: -58.4);

      expect(panic.state.value, PanicState.received);
      final m = server.ingests.single.single as Map;
      expect(m['kind'], 'event');
      expect(m['type'], 'panic');
      expect(m['lat'], -34.6);
      expect(DateTime.parse(m['ts'] as String).isUtc, isTrue);
      expect(await store.count(), 0);
    });

    test('reintentos a 2/4/8 s; si fallan, va al frente de la cola', () {
      fakeAsync((async) {
        final server = FakeServer()..status = (_, _) => 500;
        final store = MemoryStore();
        fill(store, 2);
        async.flushMicrotasks();
        final panic = PanicSender(server.api(), Outbox(store, server.api()));
        int direct() => server.ingests.where(isDirectPanic).length;

        panic.send(lon: -58.4);
        async.flushMicrotasks();
        expect(direct(), 1);
        expect(panic.state.value, PanicState.sending);

        async.elapse(const Duration(milliseconds: 1999));
        expect(direct(), 1);
        async.elapse(const Duration(milliseconds: 1)); // t=2
        expect(direct(), 2);
        async.elapse(const Duration(milliseconds: 3999));
        expect(direct(), 2);
        async.elapse(const Duration(milliseconds: 1)); // t=6
        expect(direct(), 3);
        async.elapse(const Duration(milliseconds: 7999));
        expect(direct(), 3);
        expect(panic.state.value, PanicState.sending);
        async.elapse(const Duration(milliseconds: 1)); // t=14
        expect(direct(), 4);
        expect(panic.state.value, PanicState.queued);

        store.peek(10).then((q) {
          expect(q.length, 3);
          expect(q.first.msg['type'], 'panic');
          expect(q.first.msg.containsKey('lat'), isFalse);
          expect(q[1].msg['seq'], 0);
        });
        async.flushMicrotasks();
      });
    });

    test('encolado y luego entregado por la cola → Recibido', () {
      fakeAsync((async) {
        final server = FakeServer()..status = (_, n) => n <= 4 ? 500 : 200;
        final store = MemoryStore();
        final panic = PanicSender(server.api(), Outbox(store, server.api()));

        panic.send();
        async.elapse(const Duration(seconds: 14));

        expect(server.ingests.length, 5);
        expect(panic.state.value, PanicState.received);
        store.count().then((c) => expect(c, 0));
        async.flushMicrotasks();
      });
    });
  });

  test('uuidV4 tiene formato v4', () {
    expect(
      uuidV4(),
      matches(RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$')),
    );
  });
}
