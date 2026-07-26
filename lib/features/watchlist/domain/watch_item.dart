import 'package:cloud_firestore/cloud_firestore.dart';

import 'item_comment.dart';
import 'item_reaction.dart';
import 'watch_progress.dart';

/// Situacao de um item na lista do casal.
enum WatchStatus {
  toWatch('to_watch'),
  unfinished('unfinished'),
  watched('watched');

  const WatchStatus(this.dbValue);

  /// Valor persistido no Firestore.
  final String dbValue;

  static WatchStatus fromDb(Map<String, dynamic> map) {
    final raw = map['status'] as String?;
    for (final status in WatchStatus.values) {
      if (status.dbValue == raw) return status;
    }
    // Compatibilidade: itens antigos so tinham o booleano `watched`.
    final legacyWatched = map['watched'] as bool? ?? false;
    return legacyWatched ? WatchStatus.watched : WatchStatus.toWatch;
  }
}

/// Item da watchlist do casal, persistido em
/// couples/{coupleId}/watchlist/{mediaType_tmdbId}.
class WatchItem {
  const WatchItem({
    required this.tmdbId,
    required this.mediaType,
    required this.title,
    required this.addedBy,
    required this.addedByName,
    this.posterPath,
    this.year,
    this.addedAt,
    this.status = WatchStatus.toWatch,
    this.genreIds = const [],
    this.reactions = const {},
    this.verdicts = const {},
    this.comments = const {},
    this.verdictComments = const {},
    this.progress,
    this.deletedAt,
  });

  final int tmdbId;

  /// 'movie' ou 'tv', mesmo vocabulario da TMDB.
  final String mediaType;
  final String title;
  final String? posterPath;
  final String? year;
  final String addedBy;
  final String addedByName;
  final DateTime? addedAt;
  final WatchStatus status;

  /// Ids de genero da TMDB (vem de graca na busca e nos detalhes).
  final List<int> genreIds;

  /// Reacao de cada membro ANTES de assistir: vontade, expectativa.
  final Map<String, ItemReaction> reactions;

  /// Reacao de cada membro DEPOIS de assistir: veredito.
  ///
  /// Separado de [reactions] de proposito. Conflatar os dois destroi a
  /// informacao mais valiosa que o app pode acumular, que e o historico de
  /// gosto de cada um.
  final Map<String, ItemReaction> verdicts;

  /// Comentario livre de cada membro ANTES de assistir.
  final Map<String, ItemComment> comments;

  /// Comentario livre de cada membro DEPOIS de assistir.
  ///
  /// Separado de [comments] pelo mesmo motivo que [verdicts] e separado de
  /// [reactions]: sao registros de momentos diferentes e o segundo nao
  /// substitui o primeiro.
  final Map<String, ItemComment> verdictComments;

  /// Marcador compartilhado de onde pararam. Nulo = ninguem marcou nada.
  final WatchProgress? progress;

  /// Quando o item foi mandado para a lixeira. Nulo = item ativo.
  ///
  /// A exclusao e logica de proposito. O gesto de deslizar erra facil, e
  /// desfazer precisa devolver o item COM as reacoes dos dois e o marcador
  /// de progresso. Apagando de verdade e recriando depois, esses tres
  /// campos se perderiam, porque [toMap] nao os inclui (e nao pode
  /// incluir, senao qualquer reescrita apagaria a reacao do parceiro).
  /// Guardar `deletedAt` resolve isso sem caso especial nenhum: o
  /// documento nunca deixa de existir.
  ///
  /// Nao existe `deletedBy` porque a janela de desfazer e de minutos e a
  /// lixeira nao tem tela: nao ha ninguem para quem exibir a autoria.
  final DateTime? deletedAt;

  bool get isDeleted => deletedAt != null;

  /// Id do documento: deterministico para o mesmo filme nao entrar duas vezes.
  String get docId => '${mediaType}_$tmdbId';

  bool get isMovie => mediaType == 'movie';
  bool get isSeries => !isMovie;

  /// Mapa de CRIACAO do documento.
  ///
  /// [!] NAO inclui reactions, verdicts, comments, verdictComments nem
  /// progress, e isso e proposital.
  /// Esses tres campos so sao escritos por caminho com ponto no
  /// WatchlistRepository. Se entrassem aqui, qualquer reescrita do item
  /// apagaria a reacao do parceiro e o marcador do casal.
  Map<String, dynamic> toMap() => {
        'tmdbId': tmdbId,
        'mediaType': mediaType,
        'title': title,
        'posterPath': posterPath,
        'year': year,
        'addedBy': addedBy,
        'addedByName': addedByName,
        'addedAt': FieldValue.serverTimestamp(),
        'status': status.dbValue,
        'genreIds': genreIds,
      };

  factory WatchItem.fromMap(Map<String, dynamic> map) => WatchItem(
        tmdbId: (map['tmdbId'] as num).toInt(),
        mediaType: map['mediaType'] as String? ?? 'movie',
        title: map['title'] as String? ?? '',
        posterPath: map['posterPath'] as String?,
        year: map['year'] as String?,
        addedBy: map['addedBy'] as String? ?? '',
        addedByName: map['addedByName'] as String? ?? '',
        addedAt: (map['addedAt'] as Timestamp?)?.toDate(),
        status: WatchStatus.fromDb(map),
        genreIds: (map['genreIds'] as List<dynamic>?)
                ?.map((id) => (id as num).toInt())
                .toList() ??
            const [],
        reactions: ItemReaction.mapFrom(map['reactions']),
        verdicts: ItemReaction.mapFrom(map['verdicts']),
        comments: ItemComment.mapFrom(map['comments']),
        verdictComments: ItemComment.mapFrom(map['verdictComments']),
        progress: WatchProgress.fromMap(map['progress']),
        deletedAt: (map['deletedAt'] as Timestamp?)?.toDate(),
      );
}
