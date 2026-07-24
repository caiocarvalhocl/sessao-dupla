import 'dart:io' show Platform;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../../../core/config/app_config.dart';
import '../../../core/providers/firebase_providers.dart';

class AuthRepository {
  AuthRepository(this._auth, this._firestore);
  final FirebaseAuth _auth;
  final FirebaseFirestore _firestore;

  /// Email digitado em celular chega com espaco no fim (autocompletar) e
  /// com maiusculas aleatorias (teclado capitaliza a primeira letra). O
  /// Firebase trata `Caio@x.com` e `caio@x.com` como a MESMA conta no
  /// login, mas o espaco produz `invalid-email`, erro que o usuario le
  /// como "meu email nao vale". Normalizar aqui, no unico ponto por onde
  /// todo mundo passa, evita ter que lembrar disso em cada tela.
  static String normalizeEmail(String email) => email.trim().toLowerCase();

  Future<void> signIn({required String email, required String password}) =>
      _auth.signInWithEmailAndPassword(
        email: normalizeEmail(email),
        password: password,
      );

  Future<void> signUp({
    required String name,
    required String email,
    required String password,
  }) async {
    final cleanEmail = normalizeEmail(email);
    final credential = await _auth.createUserWithEmailAndPassword(
      email: cleanEmail,
      password: password,
    );
    final user = credential.user!;
    await user.updateDisplayName(name);
    // O objeto User que o authStateChanges ja emitiu nao enxerga o
    // updateDisplayName acima; sem o reload, quem ler currentUser logo em
    // seguida ainda ve displayName nulo.
    await user.reload();
    // Documento espelho em users/{uid}: guarda o coupleId e, mais adiante,
    // o token de push (FCM) do aparelho.
    await _firestore.collection('users').doc(user.uid).set({
      'name': name,
      'email': cleanEmail,
      'coupleId': null,
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  /// Login com Google.
  ///
  /// O caminho antigo (`_auth.signInWithProvider(GoogleAuthProvider())`)
  /// delega para o fluxo OAuth generico do Firebase, que no Android nao
  /// atende o provedor google.com e derruba o app. O caminho suportado e
  /// obter o idToken pelo google_sign_in e trocar por credencial Firebase.
  Future<void> signInWithGoogle() async {
    final UserCredential result;

    if (kIsWeb) {
      // Na web o proprio SDK do Firebase abre o popup do Google.
      result = await _auth.signInWithPopup(GoogleAuthProvider());
    } else {
      final account = await GoogleSignIn.instance.authenticate(
        scopeHint: const ['email', 'profile'],
      );
      final idToken = account.authentication.idToken;
      if (idToken == null) {
        throw FirebaseAuthException(
          code: 'missing-google-id-token',
          message: 'O Google nao devolveu o token de identificacao. '
              'Confira se a impressao digital SHA-1 do app esta cadastrada '
              'no projeto do Firebase.',
        );
      }
      result = await _auth.signInWithCredential(
        GoogleAuthProvider.credential(idToken: idToken),
      );
    }

    final user = result.user!;
    final name = (user.displayName?.trim().isNotEmpty ?? false)
        ? user.displayName!.trim()
        : 'Alguem';

    final ref = _firestore.collection('users').doc(user.uid);
    final snap = await ref.get();
    if (!snap.exists) {
      await ref.set({
        'name': name,
        'email': user.email,
        'coupleId': null,
        'createdAt': FieldValue.serverTimestamp(),
      });
    } else {
      // Merge para nao apagar coupleId nem fcmToken de quem ja tinha conta.
      await ref.set({
        'name': name,
        'email': user.email,
      }, SetOptions(merge: true));
    }
  }

  /// Atualiza o nome em todos os lugares que o exibem: perfil do Auth,
  /// documento users/{uid}, o mapa memberNames do casal (se pareado) e,
  /// retroativamente, o addedByName de cada item que essa pessoa ja
  /// adicionou na watchlist (o nome e denormalizado ali por performance,
  /// entao uma edicao de nome precisa ser propagada para tras).
  Future<void> updateName({
    required String uid,
    required String name,
    String? coupleId,
  }) async {
    await _auth.currentUser?.updateDisplayName(name);

    final batch = _firestore.batch();
    batch.update(_firestore.collection('users').doc(uid), {'name': name});
    if (coupleId != null) {
      batch.update(
        _firestore.collection('couples').doc(coupleId),
        {'memberNames.$uid': name},
      );

      final itemsToFix = await _firestore
          .collection('couples')
          .doc(coupleId)
          .collection('watchlist')
          .where('addedBy', isEqualTo: uid)
          .get();
      for (final doc in itemsToFix.docs) {
        batch.update(doc.reference, {'addedByName': name});
      }
    }
    await batch.commit();
    await _auth.currentUser?.reload();
  }

  Future<void> sendPasswordReset(String email) =>
      _auth.sendPasswordResetEmail(email: normalizeEmail(email));

  Future<void> signOut() async {
    if (!kIsWeb) {
      // Sem isso o Google mantem a sessao e o proximo login entra sozinho
      // na mesma conta, sem mostrar o seletor.
      try {
        await GoogleSignIn.instance.signOut();
      } catch (error) {
        debugPrint('signOut do Google falhou (ignorado): $error');
      }
    }
    await _auth.signOut();
  }
}

final authRepositoryProvider = Provider<AuthRepository>(
  (ref) => AuthRepository(
    ref.watch(firebaseAuthProvider),
    ref.watch(firestoreProvider),
  ),
);

/// Inicializacao unica do google_sign_in 7.x. Precisa rodar antes do
/// primeiro `authenticate()`; e chamada no main.
Future<void> initGoogleSignIn() async {
  if (kIsWeb) return;
  await GoogleSignIn.instance.initialize(
    // No iOS o plugin exige o client id da plataforma; no Android ele e
    // ignorado, porque quem manda la e o SHA-1 cadastrado no Firebase.
    clientId: Platform.isIOS ? AppConfig.googleIosClientId : null,
    serverClientId: AppConfig.googleServerClientId,
  );
}
