import 'package:flutter/material.dart';

import 'api.dart';
import 'screens/client_home.dart';
import 'screens/login_screen.dart';
import 'screens/worker_home.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Api.instance.restoreSession();
  runApp(const CachuelandoApp());
}

class CachuelandoApp extends StatelessWidget {
  const CachuelandoApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Cachuelando',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      home: ListenableBuilder(
        listenable: Api.instance,
        builder: (context, _) {
          final api = Api.instance;
          if (!api.loggedIn) return const LoginScreen();
          // Una sola app con perfiles de cliente y de trabajador
          return api.user!.isWorker ? const WorkerHome() : const ClientHome();
        },
      ),
    );
  }
}
