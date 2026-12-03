import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';
import 'package:workmanager/workmanager.dart';
import '../models/task.dart';
import 'local_db.dart';

class SyncRepository {
  SyncRepository._();
  static final SyncRepository instance = SyncRepository._();

  final _local = LocalDb.instance;
  final _uuid = const Uuid();
  bool _syncing = false;

  /// Desactivamos el caché propio de Firestore: SQLite es la única fuente de verdad.
  static void configureFirestore() {
    FirebaseFirestore.instance.settings = const Settings(persistenceEnabled: false);
  }

  CollectionReference<Map<String, dynamic>>? get _col {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return null;
    return FirebaseFirestore.instance.collection('users').doc(uid).collection('tasks');
  }

  // ---------- Escritura local inmediata (Paso 3) ----------
  Future<void> create(String title) async {
    final t = Task(
      id: _uuid.v4(), // UUID generado en cliente = idempotencia
      title: title,
      isSynced: false,
      updatedAt: DateTime.now().toUtc(),
    );
    await _saveLocal(t);
  }

  Future<void> update(Task t, String newTitle) =>
      _saveLocal(t.copyWith(title: newTitle, isSynced: false, updatedAt: DateTime.now().toUtc()));

  Future<void> softDelete(Task t) =>
      _saveLocal(t.copyWith(isDeleted: true, isSynced: false, updatedAt: DateTime.now().toUtc()));

  Future<void> _saveLocal(Task t) async {
    await _local.upsert(t); // 1) guarda primero (is_synced = 0)
    scheduleBackgroundSync(); // 2) deja encolada la sync en segundo plano
    sync(); // 3) si hay red, intenta ya (si no, falla en silencio)
  }

  // ---------- WorkManager (Paso 5) ----------
  void scheduleBackgroundSync() {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    Workmanager().registerOneOffTask(
      'sync-task-id',
      'bidirectionalSync',
      constraints: Constraints(networkType: NetworkType.connected),
      existingWorkPolicy: ExistingWorkPolicy.replace,
    );
  }

  // ---------- Ciclo Push -> Ack -> Pull -> Merge (Paso 6) ----------
  Future<void> sync() async {
    if (_syncing) return;
    _syncing = true;
    try {
      await pushPending();
      await pullRemote();
    } catch (e) {
      debugPrint('Sync falló (se reintenta luego): $e');
    } finally {
      _syncing = false;
    }
  }

  Future<void> pushPending() async {
    final col = _col;
    if (col == null) return;
    for (final t in await _local.getPending()) {
      await col.doc(t.id).set({
        'title': t.title,
        'updatedAt': t.updatedAt.toUtc().toIso8601String(),
        'isDeleted': t.isDeleted,
      }).timeout(const Duration(seconds: 10)); // offline, set() se queda colgado
      await _local.markSynced(t.id, t.updatedAt); // ACK
    }
  }

  Future<void> pullRemote() async {
    final col = _col;
    if (col == null) return;
    final snap = await col.get().timeout(const Duration(seconds: 10));
    for (final doc in snap.docs) {
      final d = doc.data();
      final remoteAt = DateTime.parse(d['updatedAt'] as String).toUtc();
      final local = await _local.getById(doc.id);
      // Last-Write-Wins: gana el updated_at más reciente
      if (local == null || remoteAt.isAfter(local.updatedAt)) {
        await _local.upsert(Task(
          id: doc.id,
          title: d['title'] as String,
          isSynced: true,
          updatedAt: remoteAt,
          isDeleted: (d['isDeleted'] as bool?) ?? false,
        ));
      }
    }
  }

  /// Limpieza de sesión: purgar SQLite al cerrar sesión.
  Future<void> purgeLocal() async {
    final db = await _local.database;
    await db.delete('tasks');
    _local.notifyChanged();
  }
}
