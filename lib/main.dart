import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/router/app_router.dart';
import 'core/theme/app_theme.dart';
import 'features/auth/data/auth_repository.dart';
import 'firebase_options.dart';

/// Handler de mensagem com o app em segundo plano ou encerrado.
///
/// Roda num isolate proprio, sem nada do app inicializado, por isso o
/// Firebase precisa subir de novo aqui dentro. A anotacao vm:entry-point
/// impede o tree shaking de remover a funcao no build release, que e
/// exatamente o cenario de um app ja instalado no celular.
@pragma('vm:entry-point')
Future<void> _onBackgroundMessage(RemoteMessage message) async {
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );
  debugPrint('Push em segundo plano: ${message.messageId}');
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // firebase_options.dart e gerado pelo comando `flutterfire configure`.
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );

  FirebaseMessaging.onBackgroundMessage(_onBackgroundMessage);

  // O google_sign_in 7.x exige initialize() antes do primeiro
  // authenticate(). Falha aqui nao pode impedir o app de abrir: quem so
  // usa email e senha continua entrando normalmente.
  try {
    await initGoogleSignIn();
  } catch (error) {
    debugPrint('initGoogleSignIn falhou: $error');
  }

  runApp(const ProviderScope(child: SessaoDuplaApp()));
}

class SessaoDuplaApp extends ConsumerWidget {
  const SessaoDuplaApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(appRouterProvider);

    return MaterialApp.router(
      title: 'Sessão Dupla',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      // Tema de sala de cinema: escuro por padrao, independente do sistema.
      themeMode: ThemeMode.dark,
      routerConfig: router,
    );
  }
}
