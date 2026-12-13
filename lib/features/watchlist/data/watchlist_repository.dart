import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:dio/dio.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/firebase_providers.dart';
import '../domain/item_reaction.dart';
import '../domain/watch_item.dart';
import '../domain/watch_progress.dart';

/// Fotografia da lista: itens ativos, itens na lixeira, e se vieram do
/// cache local (sem conexao).
///
/// As duas listas saem do MESMO snapshot de proposito. Abrir um segundo
/// `snapshots()` so para os excluidos custaria uma leitura por documento de
/// novo, para dados que ja estao na mao.
typedef WatchlistSnapshot = ({
  List<WatchItem> items,
  List<WatchItem> deleted,
  bool fromCache,
});

/// Desfecho de [WatchlistRepository.add].
///
/// Um `bool` nao da mais conta: com exclusao logica e id deterministico,
/// adicionar algo que esta na lixeira e um terceiro caso, e a tela precisa
/// dizer coisas diferentes para cada um.
enum AddResult {
  /// Item novo, criado agora.
  added,

  /// Item ja estava na lista, ativo. Nada foi escrito.
  alreadyInList,

  /// Item estava na lixeira e voltou, com reacoes e progresso intactos.
  restored,
}

class WatchlistRepository {
  WatchlistRepository(this._firestore, this._auth);
  final FirebaseFirestore _firestore;
  final FirebaseAuth _auth;
  static const _pushUrl = String.fromEnvironment('PUSH_URL');
  static final _pushClient = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 5),
      receiveTimeout: const Duration(seconds: 10),
    ),
  );

  Future<void> _notify(
    String coupleId,
    String itemId,
    String uid,
    String event, {
    bool isVerdict = false,
  }) async {
    if (_pushUrl.isEmpty) return;
    try {
      final user = _auth.currentUser;
      if (user == null || user.uid != uid) return;
      final token = await user.getIdToken();
      if (token == null) return;

      await _pushClient.post<void>(
        _pushUrl,
        data: {
          'coupleId': coupleId,
          'itemId': itemId,
          'event': event,
          'isVerdict': isVerdict,
        },
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      );
    } catch (_) {}
  }

  CollectionReference<Map<String, dynamic>> _collection(String coupleId) =>
      _firestore.collection('couples').doc(coupleId).collection('watchlist');

  /// Stream em tempo real: quando o parceiro adiciona algo, a lista dos dois
  /// atualiza sozinha. E o coracao do app.
  ///
  /// includeMetadataChanges expoe se o snapshot veio do cache offline do
  /// Firestore (que ja persiste em disco por padrao no mobile), permitindo
  /// avisar na tela que os dados podem estar defasados.
  /// O filtro de excluidos acontece AQUI, no mapper, e nao na tela.
  ///
  /// Nao da para filtrar no Firestore: `where('deletedAt', '==', null)` nao
  /// casa com documento que nao TEM o campo, e nenhum item antigo tem,
  /// entao a lista inteira desapareceria. Fora que igualdade mais
  /// `orderBy('addedAt')` exigiria indice composto.
  ///
  /// Filtrar no mapper tambem cobre de graca todo mundo que consome esta
  /// stream: a lista, os chips de filtro, a contagem e o pool da roleta.
  /// Filtrar na tela cobriria a lista e deixaria a roleta sorteando item
  /// que o usuario acabou de excluir.
  Stream<WatchlistSnapshot> watch(String coupleId) => _collection(coupleId)
      .orderBy('addedAt', descending: true)
      .snapshots(includeMetadataChanges: true)
      .map((snap) {
        final all = snap.docs.map((doc) => WatchItem.fromMap(doc.data()));
        final items = <WatchItem>[];
        final deleted = <WatchItem>[];
        for (final item in all) {
          (item.isDeleted ? deleted : items).add(item);
        }
        return (
          items: items,
          deleted: deleted,
          fromCache: snap.metadata.isFromCache,
        );
      });

  /// Adiciona o item, ou nao faz nada se ele ja estiver na lista.
  ///
  /// [!] MUDANCA DE COMPORTAMENTO. Antes era `set(item.toMap())` direto, com id
  /// deterministico. Isso nao duplicava, mas REESCREVIA o documento inteiro:
  /// re-adicionar um filme ja assistido voltava o status para "quero ver", e
  /// agora apagaria tambem as reacoes dos dois e o marcador de progresso.
  ///
  /// Custa uma leitura a mais por adicao. Vale, e o retorno permite a tela
  /// avisar "ja esta na lista de voces" em vez de fingir que adicionou.
  ///
  /// [!] Com exclusao logica, o id deterministico cria um caso novo: um
  /// item na lixeira EXISTE como documento, entao sem o ramo de
  /// ressurreicao abaixo o `add` viraria no-op silencioso e o usuario
  /// adicionaria o filme pela busca sem nada acontecer na tela.
  ///
  /// [!] A ressurreicao usa `update`, JAMAIS `set(item.toMap())`. O
  /// `toMap()` nao carrega reactions, verdicts nem progress, e `set` sem
  /// merge apaga tudo que nao esta no mapa: seria justamente o dado que a
  /// exclusao logica existe para preservar.
  Future<AddResult> add(String coupleId, WatchItem item) async {
    final ref = _collection(coupleId).doc(item.docId);
    final existing = await ref.get();

    if (existing.exists) {
      final wasDeleted = existing.data()?['deletedAt'] != null;
      if (!wasDeleted) return AddResult.alreadyInList;
      await ref.update({'deletedAt': FieldValue.delete()});
      return AddResult.restored;
    }

    await ref.set(item.toMap());
    unawaited(_notify(coupleId, item.docId, item.addedBy, 'added'));
    return AddResult.added;
  }

  Future<void> setStatus(String coupleId, String docId, WatchStatus status) =>
      _collection(coupleId).doc(docId).update({
        'status': status.dbValue,
        'watchedAt':
            status == WatchStatus.watched ? FieldValue.serverTimestamp() : null,
      });

  /// Manda para a lixeira. NAO apaga.
  ///
  /// O `addedAt` fica intacto: ele e historico, e a roleta e os filtros
  /// dependem dele. O preco e que um item restaurado reaparece na posicao
  /// cronologica antiga, e nao no topo, o que pode ser longe da vista. Por
  /// isso quem chama precisa confirmar na tela nomeando o titulo, senao a
  /// restauracao parece ter falhado.
  /// [!] `Timestamp.now()` (relogio do aparelho) e NAO
  /// `FieldValue.serverTimestamp()`. Este e o ponto que fazia a tela
  /// vermelha piscar ao excluir.
  ///
  /// Um serverTimestamp chega como `null` no snapshot local enquanto o
  /// servidor nao confirma. Como o filtro da lista usa `deletedAt != null`,
  /// o eco local devolvia o item AINDA ativo, o Dismissible ja dispensado
  /// reaparecia na arvore, e o Flutter lancava "A dismissed Dismissible
  /// widget is still part of the tree". Uns 300 ms depois o servidor
  /// respondia, o item saia e o erro sumia sozinho: dai o pisca-pisca.
  ///
  /// O relogio do aparelho pode estar torto, e aqui isso nao importa: o
  /// unico consumidor de `deletedAt` e a varredura de quinze minutos.
  Future<void> remove(String coupleId, String docId) =>
      _collection(coupleId).doc(docId).update({
        'deletedAt': Timestamp.now(),
      });

  /// Desfaz [remove]. Reacoes, vereditos e progresso voltam junto porque
  /// nunca sairam do documento.
  Future<void> restore(String coupleId, String docId) =>
      _collection(coupleId).doc(docId).update({
        'deletedAt': FieldValue.delete(),
      });

  /// Apaga de verdade, sem volta. Usado apenas pela limpeza automatica.
  Future<void> purge(String coupleId, String docId) =>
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
  }) async {
    final path = '${isVerdict ? 'verdicts' : 'reactions'}.$uid';
    final doc = _collection(coupleId).doc(docId);

    if (value == null) {
      await doc.update({path: FieldValue.delete()});
      return;
    }

    await doc.update({
      path: <String, Object?>{
        'value': value.dbValue,
        'at': FieldValue.serverTimestamp(),
      },
    });
    unawaited(_notify(coupleId, docId, uid, 'reaction', isVerdict: isVerdict));
  }

  // ---------------------------------------------------------------------------
  // Comentarios livres
  // ---------------------------------------------------------------------------

  /// Grava (ou apaga, quando [text] esta vazio) o comentario de UM membro.
  ///
  /// [!] Mesma regra critica do [setReaction]: escrita por caminho com ponto
  /// (`comments.$uid`). Gravar o mapa `comments` inteiro apagaria o
  /// comentario do parceiro, e esse bug nunca aparece testando com uma conta.
  ///
  /// O texto e gravado ja com `trim`, porque teclado de celular deixa espaco
  /// no fim e `'  '` gravado viraria um comentario que existe no banco e
  /// aparece vazio na tela.
  Future<void> setComment({
    required String coupleId,
    required String docId,
    required String uid,
    required String? text,
    bool isVerdict = false,
  }) async {
    final path = '${isVerdict ? 'verdictComments' : 'comments'}.$uid';
    final doc = _collection(coupleId).doc(docId);
    final clean = text?.trim() ?? '';

    if (clean.isEmpty) {
      await doc.update({path: FieldValue.delete()});
      return;
    }

    await doc.update({
      path: <String, Object?>{
        'text': clean,
        // serverTimestamp aqui e seguro, diferente do deletedAt: nada na UI
        // decide o que exibir com base neste campo, ele so datas o
        // comentario. Nulo por um instante no eco local nao muda nada.
        'at': FieldValue.serverTimestamp(),
      },
    });
    unawaited(_notify(coupleId, docId, uid, 'comment', isVerdict: isVerdict));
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
  (ref) => WatchlistRepository(
    ref.watch(firestoreProvider),
    ref.watch(firebaseAuthProvider),
  ),
);
