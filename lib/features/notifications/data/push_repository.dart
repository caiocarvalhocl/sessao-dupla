import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/firebase_providers.dart';

/// Registro do token FCM do aparelho no perfil do usuario. A Cloud Function
/// (functions/src/index.ts) le esse token para notificar o parceiro quando
/// um item novo entra na lista.
class PushRepository {
  PushRepository(this._messaging, this._firestore);
  final FirebaseMessaging _messaging;
  final FirebaseFirestore _firestore;

  Future<void> syncToken(String uid) async {
    final settings = await _messaging.requestPermission();
    if (settings.authorizationStatus == AuthorizationStatus.denied) return;
    final token = await _messaging.getToken();
    if (token != null) await saveToken(uid, token);
  }

  Future<void> saveToken(String uid, String token) =>
      _firestore.collection('users').doc(uid).update({'fcmToken': token});

  Stream<String> get onTokenRefresh => _messaging.onTokenRefresh;
}

final pushRepositoryProvider = Provider<PushRepository>(
  (ref) => PushRepository(
    FirebaseMessaging.instance,
    ref.watch(firestoreProvider),
  ),
);

/// Bootstrap do push: pede permissao, grava o token e acompanha rotacoes.
/// Reexecuta sozinho quando o usuario logado muda.
final pushSetupProvider = FutureProvider<void>((ref) async {
  final user = ref.watch(authStateProvider).value;
  if (user == null) return;
  final repository = ref.watch(pushRepositoryProvider);
  await repository.syncToken(user.uid);
  final subscription = repository.onTokenRefresh.listen(
    (token) => repository.saveToken(user.uid, token),
  );
  ref.onDispose(subscription.cancel);
});

/// Mensagens recebidas com o app ABERTO. Em segundo plano o proprio
/// sistema mostra a notificacao; em primeiro plano quem avisa somos nos.
final foregroundPushProvider = StreamProvider<RemoteMessage>(
  (ref) => FirebaseMessaging.onMessage,
);
