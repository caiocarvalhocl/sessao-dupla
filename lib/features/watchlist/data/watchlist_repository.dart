import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/firebase_providers.dart';
import '../domain/item_reaction.dart';
import '../domain/watch_item.dart';
import '../domain/watch_progress.dart';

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

  /// Adiciona o item, ou nao faz nada se ele ja estiver na lista.
  ///
  /// [!] MUDANCA DE COMPORTAMENTO. Antes era `set(item.toMap())` direto, com id
  /// deterministico. Isso nao duplicava, mas REESCREVIA o documento inteiro:
  /// re-adicionar um filme ja assistido voltava o status para "quero ver", e
  /// agora apagaria tambem as reacoes dos dois e o marcador de progresso.
  ///
  /// Custa uma leitura a mais por adicao. Vale, e o retorno permite a tela
  /// avisar "ja esta na lista de voces" em vez de fingir que adicionou.
  Future<bool> add(String coupleId, WatchItem item) async {
    final ref = _collection(coupleId).doc(item.docId);
    final existing = await ref.get();
    if (existing.exists) return false;
    await ref.set(item.toMap());
    return true;
  }

  Future<void> setStatus(String coupleId, String docId, WatchStatus status) =>
      _collection(coupleId).doc(docId).update({
        'status': status.dbValue,
        'watchedAt':
            status == WatchStatus.watched ? FieldValue.serverTimestamp() : null,
      });

  Future<void> remove(String coupleId, String docId) =>
      _collection(coupleId).doc(docId).delete();

  // ---------------------------------------------------------------------------
  // Reacoes
  // ---------------------------------------------------------------------------

  /// Grava (ou remove, quando [value] e nulo) a reacao de UM membro.
  ///
  /// [!] CRITICO: escrita por caminho com ponto (`reactions.$uid`). Gravar o
  /// mapa `reactions` inteiro apagaria a reacao do parceiro. Esse bug nunca
  /// aparece testando sozinho e sempre aparece no uso real.
  Future<void> setReaction({
    required String coupleId,
    required String docId,
    required String uid,
    required ReactionValue? value,
    bool isVerdict = false,
  }) {
    final path = '${isVerdict ? 'verdicts' : 'reactions'}.$uid';
    final doc = _collection(coupleId).doc(docId);

    if (value == null) return doc.update({path: FieldValue.delete()});

    return doc.update({
      path: <String, Object?>{
        'value': value.dbValue,
        'at': FieldValue.serverTimestamp(),
      },
    });
  }

  // ---------------------------------------------------------------------------
  // Progresso compartilhado
  // ---------------------------------------------------------------------------

  /// Grava o marcador e, se o item ainda estava em "quero ver", promove para
  /// "comecamos".
  ///
  /// O status continua sendo a fonte unica de verdade do ciclo de vida; o
  /// progresso so o empurra para frente. Marcar como assistido continua sendo
  /// [setStatus], que voce ja tem.
  ///
  /// A checagem de retrocesso NAO acontece aqui: e decisao de UI (perguntar ao
  /// usuario). Use [WatchProgress.wouldRegressFrom] antes de chamar.
  Future<void> setProgress({
    required String coupleId,
    required String docId,
    required String uid,
    required WatchProgress progress,
    required WatchStatus currentStatus,
  }) {
    final payload = <String, Object?>{
      'progress': <String, Object?>{
        'season': progress.season,
        'episode': progress.episode,
        'positionMinutes': progress.positionMinutes,
        'updatedBy': uid,
        'updatedAt': FieldValue.serverTimestamp(),
      },
    };

    if (currentStatus == WatchStatus.toWatch) {
      payload['status'] = WatchStatus.unfinished.dbValue;
    }

    return _collection(coupleId).doc(docId).update(payload);
  }

  /// Caminho rapido do card: avanca um episodio e zera o minuto.
  ///
  /// Este gesto precisa custar UM toque. Se o usuario tiver que abrir
  /// formulario toda vez, o campo nunca vai ser preenchido e a feature morre.
  Future<void> advanceEpisode({
    required String coupleId,
    required String docId,
    required String uid,
    required WatchProgress? current,
    required WatchStatus currentStatus,
    int? episodesInSeason,
  }) {
    final season = current?.season ?? 1;
    final episode = (current?.episode ?? 0) + 1;
    final rollsOver = episodesInSeason != null && episode > episodesInSeason;

    return setProgress(
      coupleId: coupleId,
      docId: docId,
      uid: uid,
      currentStatus: currentStatus,
      progress: WatchProgress(
        season: rollsOver ? season + 1 : season,
        episode: rollsOver ? 1 : episode,
        positionMinutes: 0,
      ),
    );
  }

  Future<void> clearProgress(String coupleId, String docId) =>
      _collection(coupleId).doc(docId).update({'progress': FieldValue.delete()});
}

final watchlistRepositoryProvider = Provider<WatchlistRepository>(
  (ref) => WatchlistRepository(ref.watch(firestoreProvider)),
);
