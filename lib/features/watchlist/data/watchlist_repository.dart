import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/firebase_providers.dart';
import '../domain/watch_item.dart';

/// Fotografia da lista: itens + se vieram do cache local (sem conexao).
typedef WatchlistSnapshot = ({List<WatchItem> items, bool fromCache});

class WatchlistRepository {
  WatchlistRepository(this._firestore);
  final FirebaseFirestore _firestore;

  CollectionReference<Map<String, dynamic>> _collection(String coupleId) =>
      _firestore.collection('couples').doc(coupleId).collection('watchlist');

  /// Stream em tempo real: quando o parceiro adiciona algo, a lista dos dois
  /// atualiza sozinha. E o coracao do app.
  ///
  /// includeMetadataChanges expoe se o snapshot veio do cache offline do
  /// Firestore (que ja persiste em disco por padrao no mobile), permitindo
  /// avisar na tela que os dados podem estar defasados.
  Stream<WatchlistSnapshot> watch(String coupleId) => _collection(coupleId)
      .orderBy('addedAt', descending: true)
      .snapshots(includeMetadataChanges: true)
      .map(
        (snap) => (
          items:
              snap.docs.map((doc) => WatchItem.fromMap(doc.data())).toList(),
          fromCache: snap.metadata.isFromCache,
        ),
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
