import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import 'collector.dart';

class SqliteStore implements QueueStore {
  SqliteStore._(this._db);
  final Database _db;

  static Future<SqliteStore> open() async {
    final db = await openDatabase(
      '${await getDatabasesPath()}/outbox.db',
      version: 2,
      onCreate: (db, _) async {
        await db.execute(
          'CREATE TABLE q (id INTEGER PRIMARY KEY AUTOINCREMENT, '
          'prio INTEGER NOT NULL DEFAULT 0, body TEXT NOT NULL)',
        );
        await _v2(db);
      },
      onUpgrade: (db, _, _) => _v2(db),
    );
    return SqliteStore._(db);
  }

  /// sent: cuándo se entregó (ms); null = pendiente. r: marcas de reenvío ya atendidas.
  static Future<void> _v2(Database db) async {
    await db.execute('ALTER TABLE q ADD COLUMN sent INTEGER');
    await db.execute('CREATE TABLE r (marker TEXT PRIMARY KEY)');
  }

  static const _keep = Duration(hours: 72);
  int get _now => DateTime.now().millisecondsSinceEpoch;

  @override
  Future<void> add(Msg msg, {bool front = false}) =>
      _db.insert('q', {'prio': front ? 1 : 0, 'body': jsonEncode(msg)});

  @override
  Future<List<QueuedMsg>> peek(int limit) async {
    final rows = await _db.query('q', where: 'sent IS NULL', orderBy: 'prio DESC, id ASC', limit: limit);
    return [
      for (final r in rows)
        QueuedMsg(r['id'] as int, jsonDecode(r['body'] as String) as Msg),
    ];
  }

  @override
  Future<void> remove(List<int> ids) =>
      _db.delete('q', where: 'id IN (${List.filled(ids.length, '?').join(',')})', whereArgs: ids);

  @override
  Future<void> markSent(List<int> ids) async {
    await _db.update('q', {'sent': _now}, where: 'id IN (${List.filled(ids.length, '?').join(',')})', whereArgs: ids);
    await _db.delete('q', where: 'sent < ?', whereArgs: [_now - _keep.inMilliseconds]);
  }

  @override
  Future<void> keepSent(Msg msg) => _db.insert('q', {'prio': 1, 'body': jsonEncode(msg), 'sent': _now});

  @override
  Future<void> requeue(String marker) => _db.transaction((t) async {
        final nueva = await t.rawInsert('INSERT OR IGNORE INTO r (marker) VALUES (?)', [marker]);
        if (nueva > 0) await t.update('q', {'sent': null}, where: 'sent IS NOT NULL');
      });

  @override
  Future<void> forgetSent() => _db.delete('q', where: 'sent IS NOT NULL');

  @override
  Future<int> count() async =>
      Sqflite.firstIntValue(await _db.rawQuery('SELECT COUNT(*) FROM q WHERE sent IS NULL')) ?? 0;
}
