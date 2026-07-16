import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/firebase_providers.dart';

class AuthRepository {
  AuthRepository(this._auth, this._firestore);
  final FirebaseAuth _auth;
  final FirebaseFirestore _firestore;

  Future<void> signIn({required String email, required String password}) =>
      _auth.signInWithEmailAndPassword(email: email, password: password);

  Future<void> signUp({
    required String name,
    required String email,
    required String password,
  }) async {
    final credential = await _auth.createUserWithEmailAndPassword(
      email: email,
      password: password,
    );
    final user = credential.user!;
    await user.updateDisplayName(name);
    // Documento espelho em users/{uid}: guarda o coupleId e, mais adiante,
    // o token de push (FCM) do aparelho.
    await _firestore.collection('users').doc(user.uid).set({
      'name': name,
      'email': email,
      'coupleId': null,
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  /// Login com Google sem pacote extra: o signInWithProvider abre o fluxo
  /// nativo/web do proprio Firebase Auth. Requer o provedor Google ativado
  /// no Console e a impressao digital SHA-1 registrada no app Android.
  Future<void> signInWithGoogle() async {
    final credential = await _auth.signInWithProvider(GoogleAuthProvider());
    final user = credential.user!;
    // Primeira vez com Google: cria o documento espelho que o cadastro por
    // email cria manualmente.
    final doc = _firestore.collection('users').doc(user.uid);
    final snap = await doc.get();
    if (!snap.exists) {
      await doc.set({
        'name': user.displayName ?? 'Alguém',
        'email': user.email,
        'coupleId': null,
        'createdAt': FieldValue.serverTimestamp(),
      });
    }
  }

  /// Atualiza o nome em todos os lugares que o exibem: perfil do Auth,
  /// documento users/{uid}, o mapa memberNames do casal (se pareado) e,
  /// retroativamente, o addedByName de cada item que essa pessoa já
  /// adicionou na watchlist (o nome é denormalizado ali por performance,
  /// então uma edição de nome precisa ser propagada para trás).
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
      _auth.sendPasswordResetEmail(email: email);

  Future<void> signOut() => _auth.signOut();
}

final authRepositoryProvider = Provider<AuthRepository>(
  (ref) => AuthRepository(
    ref.watch(firebaseAuthProvider),
    ref.watch(firestoreProvider),
  ),
);