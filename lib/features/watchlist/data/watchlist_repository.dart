import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/firebase_providers.dart';
import '../domain/watch_item.dart';

class WatchlistRepository {
  WatchlistRepository(this._firestore);
  final FirebaseFirestore _firestore;

  CollectionReference<Map<String, dynamic>> _collection(String coupleId) =>
      _firestore.collection('couples').doc(coupleId).collection('watchlist');

  /// Stream em tempo real: quando o parceiro adiciona algo, a lista dos dois
  /// atualiza sozinha. E o coracao do app.
  Stream<List<WatchItem>> watch(String coupleId) => _collection(coupleId)
      .orderBy('addedAt', descending: true)
      .snapshots()
      .map(
        (snap) =>
            snap.docs.map((doc) => WatchItem.fromMap(doc.data())).toList(),
      );

  /// set() com id deterministico: adicionar o mesmo filme duas vezes apenas
  /// sobrescreve, nao duplica.
  Future<void> add(String coupleId, WatchItem item) =>
      _collection(coupleId).doc(item.docId).set(item.toMap());

  Future<void> setStatus(String coupleId, String docId, WatchStatus status) =>
      _collection(coupleId).doc(docId).update({
        'status': status.dbValue,
        'watchedAt':
            status == WatchStatus.watched ? FieldValue.serverTimestamp() : null,
      });

  Future<void> remove(String coupleId, String docId) =>
      _collection(coupleId).doc(docId).delete();
}

final watchlistRepositoryProvider = Provider<WatchlistRepository>(
  (ref) => WatchlistRepository(ref.watch(firestoreProvider)),
);
