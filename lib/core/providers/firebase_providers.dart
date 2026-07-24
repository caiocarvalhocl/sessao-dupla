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

/// Nome do usuario logado, na ordem de confianca correta.
///
/// `User.displayName` vem do objeto que o authStateChanges emitiu no
/// login e NAO acompanha um updateDisplayName posterior, entao usar ele
/// como fonte primaria era o que gravava "Alguem" no memberNames do casal.
/// O documento users/{uid} e o valor canonico e chega por stream.
final currentUserNameProvider = Provider<String?>((ref) {
  final fromDoc = ref.watch(currentUserDocProvider).value?['name'] as String?;
  if (fromDoc != null && fromDoc.trim().isNotEmpty) return fromDoc.trim();
  final fromAuth = ref.watch(authStateProvider).value?.displayName;
  if (fromAuth != null && fromAuth.trim().isNotEmpty) return fromAuth.trim();
  return null;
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
