import 'dart:convert';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'models.dart';

/// The phone's own SQLite database.
///
/// records: every workshop record as JSON, by kind (job, customer, ...) and id
/// outbox:  changes made on the phone, in order, waiting to be sent to the server
/// meta:    small values such as the last sync time
class LocalDb {
  Database? _db;

  Database get db {
    final d = _db;
    if (d == null) throw StateError('Local database is not open');
    return d;
  }

  Future<void> open() async {
    final dir = await getDatabasesPath();
    _db = await openDatabase(
      p.join(dir, 'garagedesk.db'),
      version: 1,
      onCreate: (db, version) async {
        await db.execute('CREATE TABLE records (kind TEXT NOT NULL, id TEXT NOT NULL, data TEXT NOT NULL, PRIMARY KEY (kind, id))');
        await db.execute('''
          CREATE TABLE outbox (
            seq INTEGER PRIMARY KEY AUTOINCREMENT,
            op_id TEXT NOT NULL,
            method TEXT NOT NULL,
            path TEXT NOT NULL,
            body TEXT,
            label TEXT NOT NULL,
            created_at TEXT NOT NULL,
            state TEXT NOT NULL,
            error TEXT
          )''');
        await db.execute('CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT)');
      },
    );
  }

  /* ---------- records ---------- */

  Future<Map<String, List<Map<String, dynamic>>>> loadAll() async {
    final rows = await db.query('records');
    final out = <String, List<Map<String, dynamic>>>{};
    for (final r in rows) {
      final kind = r['kind'] as String;
      out.putIfAbsent(kind, () => []).add(Map<String, dynamic>.from(jsonDecode(r['data'] as String) as Map));
    }
    return out;
  }

  Future<void> put(String kind, String id, Map<String, dynamic> data) async {
    await db.insert('records', {'kind': kind, 'id': id, 'data': jsonEncode(data)}, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> remove(String kind, String id) async {
    await db.delete('records', where: 'kind = ? AND id = ?', whereArgs: [kind, id]);
  }

  /// Replaces every record with a fresh copy from the server, in one transaction.
  Future<void> replaceAll(Map<String, List<Map<String, dynamic>>> byKind) async {
    await db.transaction((txn) async {
      await txn.delete('records');
      final batch = txn.batch();
      byKind.forEach((kind, list) {
        for (final data in list) {
          batch.insert('records', {'kind': kind, 'id': '${data['id']}', 'data': jsonEncode(data)},
              conflictAlgorithm: ConflictAlgorithm.replace);
        }
      });
      await batch.commit(noResult: true);
    });
  }

  /* ---------- meta ---------- */

  Future<String?> getMeta(String key) async {
    final rows = await db.query('meta', where: 'key = ?', whereArgs: [key]);
    return rows.isEmpty ? null : rows.first['value'] as String?;
  }

  Future<void> setMeta(String key, String? value) async {
    await db.insert('meta', {'key': key, 'value': value}, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  /* ---------- outbox ---------- */

  Future<List<OutboxOp>> outbox() async {
    final rows = await db.query('outbox', orderBy: 'seq');
    return rows
        .map((r) => OutboxOp(
              seq: r['seq'] as int,
              opId: r['op_id'] as String,
              method: r['method'] as String,
              path: r['path'] as String,
              body: r['body'] == null ? null : Map<String, dynamic>.from(jsonDecode(r['body'] as String) as Map),
              label: r['label'] as String,
              createdAt: r['created_at'] as String,
              state: r['state'] as String,
              error: r['error'] as String?,
            ))
        .toList();
  }

  Future<int> addOp(OutboxOp op) {
    return db.insert('outbox', {
      'op_id': op.opId,
      'method': op.method,
      'path': op.path,
      'body': op.body == null ? null : jsonEncode(op.body),
      'label': op.label,
      'created_at': op.createdAt,
      'state': op.state,
      'error': op.error,
    });
  }

  Future<void> updateOp(OutboxOp op) async {
    await db.update('outbox', {'state': op.state, 'error': op.error}, where: 'seq = ?', whereArgs: [op.seq]);
  }

  Future<void> deleteOp(int seq) async {
    await db.delete('outbox', where: 'seq = ?', whereArgs: [seq]);
  }

  /// Sign-out: nothing of this garage stays on the phone.
  Future<void> clear() async {
    await db.delete('records');
    await db.delete('outbox');
    await db.delete('meta');
  }
}
