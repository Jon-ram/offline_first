import 'dart:async';
import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';
import '../models/task.dart';

/// SQLite = única fuente de verdad. La UI solo escucha este Stream.
class LocalDb {
  LocalDb._();
  static final LocalDb instance = LocalDb._();

  Database? _db;
  final _changes = StreamController<void>.broadcast();

  Future<Database> get database async => _db ??= await _open();

  Future<Database> _open() async {
    final path = join(await getDatabasesPath(), 'offline_first.db');
    return openDatabase(
      path,
      version: 1,
      onCreate: (db, _) => db.execute('''
        CREATE TABLE tasks (
          id TEXT PRIMARY KEY,
          title TEXT NOT NULL,
          is_synced INTEGER DEFAULT 0,
          updated_at TEXT NOT NULL,
          is_deleted INTEGER DEFAULT 0
        )
      '''),
    );
  }

  /// Avisa a la UI que algo cambió (también útil al volver de segundo plano,
  /// porque WorkManager corre en otro isolate y no comparte este Stream).
  void notifyChanged() => _changes.add(null);

  Future<void> upsert(Task t) async {
    final db = await database;
    await db.insert('tasks', t.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
    notifyChanged();
  }

  Future<Task?> getById(String id) async {
    final db = await database;
    final rows = await db.query('tasks', where: 'id = ?', whereArgs: [id], limit: 1);
    return rows.isEmpty ? null : Task.fromMap(rows.first);
  }

  Future<List<Task>> getVisible() async {
    final db = await database;
    final rows = await db.query('tasks', where: 'is_deleted = 0', orderBy: 'updated_at DESC');
    return rows.map(Task.fromMap).toList();
  }

  Future<List<Task>> getPending() async {
    final db = await database;
    final rows = await db.query('tasks', where: 'is_synced = 0');
    return rows.map(Task.fromMap).toList();
  }

  /// Solo marca sincronizado si el registro NO cambió mientras se subía.
  Future<void> markSynced(String id, DateTime expectedUpdatedAt) async {
    final db = await database;
    await db.update(
      'tasks',
      {'is_synced': 1},
      where: 'id = ? AND updated_at = ?',
      whereArgs: [id, expectedUpdatedAt.toUtc().toIso8601String()],
    );
    notifyChanged();
  }

  Stream<List<Task>> watchVisible() async* {
    yield await getVisible();
    await for (final _ in _changes.stream) {
      yield await getVisible();
    }
  }
}
