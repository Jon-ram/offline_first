import 'dart:async';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:workmanager/workmanager.dart';
import 'data/local_db.dart';
import 'data/sync_repository.dart';
import 'firebase_options.dart';
import 'models/task.dart';
import 'sync/background.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  SyncRepository.configureFirestore();

  if (FirebaseAuth.instance.currentUser == null) {
    try {
      await FirebaseAuth.instance.signInAnonymously(); // requiere red la 1ª vez
    } catch (e) {
      debugPrint('Auth anónima falló: $e');
    }
  }

  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    await Workmanager().initialize(callbackDispatcher, isInDebugMode: true);
  }
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Offline-First',
        theme: ThemeData(colorSchemeSeed: Colors.teal, useMaterial3: true),
        home: const HomePage(),
      );
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with WidgetsBindingObserver {
  final _repo = SyncRepository.instance;
  StreamSubscription<List<ConnectivityResult>>? _sub;
  bool _online = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Connectivity().checkConnectivity().then(_onConnectivity);
    _sub = Connectivity().onConnectivityChanged.listen(_onConnectivity);
  }

  void _onConnectivity(List<ConnectivityResult> res) {
    final online = !res.contains(ConnectivityResult.none);
    if (mounted) setState(() => _online = online);
    if (online) _repo.sync(); // dispara la cola al recuperar señal
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      LocalDb.instance.notifyChanged(); // WorkManager pudo cambiar la BD
      if (_online) _repo.sync();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _editDialog({Task? task}) async {
    final ctrl = TextEditingController(text: task?.title ?? '');
    final text = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(task == null ? 'Nueva tarea' : 'Editar tarea'),
        content: TextField(controller: ctrl, autofocus: true),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text.trim()), child: const Text('Guardar')),
        ],
      ),
    );
    if (text == null || text.isEmpty) return;
    task == null ? await _repo.create(text) : await _repo.update(task, text);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Tareas Offline-First'),
        actions: [IconButton(icon: const Icon(Icons.sync), onPressed: _repo.sync)],
      ),
      body: Column(
        children: [
          if (!_online)
            Container(
              width: double.infinity,
              color: Colors.orange.shade700,
              padding: const EdgeInsets.all(6),
              child: const Text('Sin conexión: los cambios se guardan local',
                  textAlign: TextAlign.center, style: TextStyle(color: Colors.white)),
            ),
          Expanded(
            child: StreamBuilder<List<Task>>(
              stream: LocalDb.instance.watchVisible(),
              builder: (context, snap) {
                final tasks = snap.data ?? [];
                if (tasks.isEmpty) return const Center(child: Text('Sin tareas'));
                return ListView.builder(
                  itemCount: tasks.length,
                  itemBuilder: (_, i) {
                    final t = tasks[i];
                    return ListTile(
                      leading: Icon(t.isSynced ? Icons.cloud_done : Icons.cloud_off,
                          color: t.isSynced ? Colors.teal : Colors.orange),
                      title: Text(t.title),
                      subtitle: Text(t.updatedAt.toLocal().toString()),
                      onTap: () => _editDialog(task: t),
                      trailing: IconButton(
                          icon: const Icon(Icons.delete_outline), onPressed: () => _repo.softDelete(t)),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(onPressed: () => _editDialog(), child: const Icon(Icons.add)),
    );
  }
}
