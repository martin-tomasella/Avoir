import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import 'collector.dart';

class SqliteStore implements QueueStore {
  SqliteStore._(this._db);
  final Database _db;

  static Future<SqliteStore> open() async {
    final db = await openDatabase(
      '${await getDatabasesPath()}/outbox.db',
      version: 1,
      onCreate: (db, _) => db.execute(
        'CREATE TABLE q (id INTEGER PRIMARY KEY AUTOINCREMENT, '
        'prio INTEGER NOT NULL DEFAULT 0, body TEXT NOT NULL)',
      ),
    );
    return SqliteStore._(db);
  }

  @override
  Future<void> add(Msg msg, {bool front = false}) =>
      _db.insert('q', {'prio': front ? 1 : 0, 'body': jsonEncode(msg)});

  @override
  Future<List<QueuedMsg>> peek(int limit) async {
    final rows = await _db.query('q', orderBy: 'prio DESC, id ASC', limit: limit);
    return [
      for (final r in rows)
        QueuedMsg(r['id'] as int, jsonDecode(r['body'] as String) as Msg),
    ];
  }

  @override
  Future<void> remove(List<int> ids) =>
      _db.delete('q', where: 'id IN (${List.filled(ids.length, '?').join(',')})', whereArgs: ids);

  @override
  Future<int> count() async =>
      Sqflite.firstIntValue(await _db.rawQuery('SELECT COUNT(*) FROM q')) ?? 0;
}
