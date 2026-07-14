import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Instancias do Firebase expostas como providers, para facilitar
/// substituicao em testes.
final firebaseAuthProvider = Provider<FirebaseAuth>(
  (ref) => FirebaseAuth.instance,
);

final firestoreProvider = Provider<FirebaseFirestore>(
  (ref) => FirebaseFirestore.instance,
);

/// Stream do estado de autenticacao (usuario logado ou null).
final authStateProvider = StreamProvider<User?>((ref) {
  return ref.watch(firebaseAuthProvider).authStateChanges();
});

/// Documento users/{uid} do usuario logado, em tempo real.
/// E daqui que sai o coupleId que liga o usuario ao casal.
final currentUserDocProvider = StreamProvider<Map<String, dynamic>?>((ref) {
  final user = ref.watch(authStateProvider).value;
  if (user == null) return Stream.value(null);
  return ref
      .watch(firestoreProvider)
      .collection('users')
      .doc(user.uid)
      .snapshots()
      .map((snap) => snap.data());
});

/// Atalho: id do casal do usuario logado (null = ainda nao pareado).
final coupleIdProvider = Provider<String?>((ref) {
  final doc = ref.watch(currentUserDocProvider).value;
  return doc?['coupleId'] as String?;
});

/// Documento couples/{coupleId} do casal atual, em tempo real.
final coupleDocProvider = StreamProvider<Map<String, dynamic>?>((ref) {
  final coupleId = ref.watch(coupleIdProvider);
  if (coupleId == null) return Stream.value(null);
  return ref
      .watch(firestoreProvider)
      .collection('couples')
      .doc(coupleId)
      .snapshots()
      .map((snap) => snap.data());
});
