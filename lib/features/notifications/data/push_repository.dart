import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/firebase_providers.dart';

/// Diagnostico do push visivel na tela de Perfil. Sem isso, uma falha de
/// permissao ou de gravacao do token so aparece no logcat, que nao existe
/// num aparelho ja publicado.
enum PushState {
  /// Permissao concedida e token gravado em users/{uid}.fcmToken.
  ok,

  /// O sistema bloqueou as notificacoes para o app.
  denied,

  /// Permissao ok, mas o FCM nao devolveu token (Play Services desatualizado,
  /// aparelho sem Google, rede bloqueada).
  noToken,

  /// A gravacao em users/{uid} falhou (regra do Firestore, offline).
  saveFailed,
}

/// Registro do token FCM do aparelho no perfil do usuario. A Cloud Function
/// (functions/src/index.ts) le esse token para notificar o parceiro quando
/// um item novo entra na lista.
class PushRepository {
  PushRepository(this._messaging, this._firestore);
  final FirebaseMessaging _messaging;
  final FirebaseFirestore _firestore;

  Future<PushState> syncToken(String uid) async {
    final settings = await _messaging.requestPermission();
    final blocked =
        settings.authorizationStatus == AuthorizationStatus.denied;

    // Mesmo com a exibicao bloqueada o token continua valido, entao ele e
    // gravado assim mesmo: o dia em que o usuario liberar nas configuracoes
    // do sistema, o push ja chega sem precisar reabrir o app.
    String? token;
    try {
      token = await _messaging.getToken();
    } catch (error) {
      debugPrint('getToken falhou: $error');
      return PushState.noToken;
    }
    if (token == null) return PushState.noToken;

    try {
      await saveToken(uid, token);
    } catch (error) {
      debugPrint('Nao consegui gravar o fcmToken: $error');
      return PushState.saveFailed;
    }
    return blocked ? PushState.denied : PushState.ok;
  }

  /// `set` com merge em vez de `update`: se o documento espelho ainda nao
  /// existir (conta antiga, criacao interrompida), o update lanca
  /// not-found e o token some sem ninguem perceber.
  Future<void> saveToken(String uid, String token) =>
      _firestore.collection('users').doc(uid).set(
        {'fcmToken': token, 'fcmTokenUpdatedAt': FieldValue.serverTimestamp()},
        SetOptions(merge: true),
      );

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
final pushSetupProvider = FutureProvider<PushState?>((ref) async {
  final user = ref.watch(authStateProvider).value;
  if (user == null) return null;
  final repository = ref.watch(pushRepositoryProvider);

  final subscription = repository.onTokenRefresh.listen(
    (token) => repository.saveToken(user.uid, token),
    onError: (Object error) => debugPrint('onTokenRefresh: $error'),
  );
  ref.onDispose(subscription.cancel);

  return repository.syncToken(user.uid);
});

/// Mensagens recebidas com o app ABERTO. Em segundo plano o proprio
/// sistema mostra a notificacao; em primeiro plano quem avisa somos nos.
final foregroundPushProvider = StreamProvider<RemoteMessage>(
  (ref) => FirebaseMessaging.onMessage,
);
