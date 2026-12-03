import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/widgets.dart';
import 'package:workmanager/workmanager.dart';
import '../data/sync_repository.dart';
import '../firebase_options.dart';

/// Debe ser función de nivel superior. Corre en OTRO isolate:
/// hay que reinicializar Firebase y no se comparte nada con la app.
@pragma('vm:entry-point')
void callbackDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    WidgetsFlutterBinding.ensureInitialized();
    await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
    SyncRepository.configureFirestore();
    await FirebaseAuth.instance.authStateChanges().first; // espera a restaurar sesión
    await SyncRepository.instance.sync();
    return true;
  });
}
