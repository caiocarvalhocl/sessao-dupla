import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/firebase_providers.dart';

class CoupleRepository {
  CoupleRepository(this._firestore);
  final FirebaseFirestore _firestore;

  // Sem 0/O/1/I/L para o codigo ser facil de ditar em voz alta.
  static const _alphabet = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';

  String _generateCode() {
    final random = Random.secure();
    return List.generate(
      6,
      (_) => _alphabet[random.nextInt(_alphabet.length)],
    ).join();
  }

  /// Cria o casal com o usuario atual como primeiro membro e devolve o
  /// codigo de convite. O mapeamento codigo -> casal vive numa colecao
  /// separada (inviteCodes) para o parceiro conseguir localizar o casal
  /// sem precisar de permissao de leitura em couples.
  Future<String> createCouple({
    required String uid,
    required String name,
  }) async {
    final code = _generateCode();
    final coupleRef = _firestore.collection('couples').doc();

    final batch = _firestore.batch();
    batch.set(coupleRef, {
      'members': [uid],
      'memberNames': {uid: name},
      'inviteCode': code,
      'createdAt': FieldValue.serverTimestamp(),
    });
    batch.set(_firestore.collection('inviteCodes').doc(code), {
      'coupleId': coupleRef.id,
      'createdAt': FieldValue.serverTimestamp(),
    });
    batch.update(_firestore.collection('users').doc(uid), {
      'coupleId': coupleRef.id,
    });
    await batch.commit();
    return code;
  }

  /// Entra num casal existente usando o codigo de convite.
  Future<void> joinCouple({
    required String uid,
    required String name,
    required String code,
  }) async {
    final normalized = code.trim().toUpperCase();
    final inviteSnap =
        await _firestore.collection('inviteCodes').doc(normalized).get();
    if (!inviteSnap.exists) {
      throw StateError('Código não encontrado. Confere com seu par?');
    }
    final coupleId = inviteSnap.data()!['coupleId'] as String;

    final coupleRef = _firestore.collection('couples').doc(coupleId);
    final coupleSnap = await coupleRef.get();
    final members =
        List<String>.from(coupleSnap.data()?['members'] as List? ?? []);
    if (members.length >= 2 && !members.contains(uid)) {
      throw StateError('Esse casal já está completo.');
    }

    final batch = _firestore.batch();
    batch.update(coupleRef, {
      'members': FieldValue.arrayUnion([uid]),
      'memberNames.$uid': name,
    });
    batch.update(_firestore.collection('users').doc(uid), {
      'coupleId': coupleId,
    });
    await batch.commit();
  }
}

final coupleRepositoryProvider = Provider<CoupleRepository>(
  (ref) => CoupleRepository(ref.watch(firestoreProvider)),
);
