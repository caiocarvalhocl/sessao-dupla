import 'dart:io' show Platform;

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

  /// So iOS: o aparelho nunca completou o handshake com a Apple, entao
  /// nenhum token APNs existe. Sintoma quase sempre de perfil de
  /// provisionamento sem `aps-environment`, ou seja, gerado antes da
  /// capability Push Notifications ser marcada no App ID. O token do FCM
  /// ate e emitido, o Firestore ate grava, e o push nunca chega: falha
  /// silenciosa que so aparece aqui.
  noApns,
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

    // No iOS, pedir o token do FCM antes do sistema terminar o handshake
    // nativo com a Apple (APNs) pode gerar um token sem vinculacao solida
    // de ambiente (sandbox/producao), causando falhas silenciosas de
    // entrega mais tarde mesmo com a chave certa cadastrada no Firebase.
    // O APNs token so fica disponivel depois de requestPermission, entao
    // isso tem que vir DEPOIS da chamada acima, nunca antes.
    var apnsReady = true;
    if (!kIsWeb && Platform.isIOS) {
      apnsReady = await _waitForApnsToken();
      if (!apnsReady) {
        debugPrint(
          'APNS token nao chegou a tempo; o token do FCM sai sem vinculacao '
          'de ambiente e o push nunca chega.',
        );
      }
    }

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
      await saveToken(uid, token, apnsReady: apnsReady);
    } catch (error) {
      debugPrint('Nao consegui gravar o fcmToken: $error');
      return PushState.saveFailed;
    }
    if (!apnsReady) return PushState.noApns;
    return blocked ? PushState.denied : PushState.ok;
  }

  /// Espera o token nativo da Apple ficar pronto, tentando por ate ~5s.
  /// `getAPNSToken()` pode devolver nulo por uma fracao de segundo logo
  /// apos a permissao ser concedida; um punhado de tentativas curtas
  /// resolve sem travar a inicializacao do app por muito tempo.
  Future<bool> _waitForApnsToken() async {
    for (var tentativa = 0; tentativa < 10; tentativa++) {
      final apnsToken = await _messaging.getAPNSToken();
      if (apnsToken != null) return true;
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
    return false;
  }

  /// `set` com merge em vez de `update`: se o documento espelho ainda nao
  /// existir (conta antiga, criacao interrompida), o update lanca
  /// not-found e o token some sem ninguem perceber.
  /// Id do documento do aparelho. Uso o proprio token porque ele ja e
  /// unico por instalacao e nao exige guardar nada no disco do aparelho
  /// (nenhuma dependencia nova, nenhum id sobrevivendo a desinstalacao).
  /// O preco e que uma rotacao de token cria um documento novo e deixa o
  /// antigo para tras; isso se resolve sozinho, porque o FCM responde
  /// UNREGISTERED para o token velho e a Cloud Function apaga o documento
  /// na primeira tentativa de envio. O alfabeto do token e base64url, que
  /// nao inclui barra, mas a troca abaixo fica como cinto de seguranca:
  /// barra em id de documento quebraria o caminho da colecao.
  static String deviceIdFor(String token) => token.replaceAll('/', '_');

  static String get _platform => kIsWeb
      ? 'web'
      : Platform.isIOS
          ? 'ios'
          : 'android';

  /// Grava o aparelho em users/{uid}/devices/{deviceId}.
  ///
  /// O campo antigo users/{uid}.fcmToken continua sendo escrito por
  /// enquanto: enquanto existir gente com a versao anterior instalada, a
  /// Cloud Function precisa do caminho antigo como reserva. Pode sair
  /// depois que todo mundo atualizar.
  ///
  /// `apnsReady` e `platform` nao servem para o envio, servem para
  /// diagnostico: num aparelho distribuido por TestFlight nao ha logcat
  /// nem console, entao a unica forma de saber por que o push nao chegou e
  /// ler esses campos no Firestore.
  Future<void> saveToken(String uid, String token, {bool apnsReady = true}) async {
    final user = _firestore.collection('users').doc(uid);
    final batch = _firestore.batch();

    batch.set(
      user.collection('devices').doc(deviceIdFor(token)),
      {
        'token': token,
        'platform': _platform,
        'apnsReady': apnsReady,
        'updatedAt': FieldValue.serverTimestamp(),
      },
      SetOptions(merge: true),
    );

    batch.set(
      user,
      {
        'fcmToken': token,
        'fcmTokenUpdatedAt': FieldValue.serverTimestamp(),
        'pushPlatform': _platform,
        'apnsReady': apnsReady,
      },
      SetOptions(merge: true),
    );

    await batch.commit();
  }

  /// Apaga o registro DESTE aparelho no logout. Sem isso, o celular
  /// continuaria recebendo as notificacoes do casal depois que a pessoa
  /// saiu da conta nele, que e um vazamento pequeno mas real, e o tipo de
  /// coisa que aparece justamente quando um dos dois empresta o celular.
  Future<void> removeCurrentDevice(String uid) async {
    final String? token;
    try {
      token = await _messaging.getToken();
    } catch (error) {
      debugPrint('getToken no logout falhou (ignorado): $error');
      return;
    }
    if (token == null) return;
    try {
      await _firestore
          .collection('users')
          .doc(uid)
          .collection('devices')
          .doc(deviceIdFor(token))
          .delete();
    } catch (error) {
      debugPrint('Nao consegui apagar o aparelho no logout: $error');
    }
  }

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
