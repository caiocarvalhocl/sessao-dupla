import 'package:cloud_firestore/cloud_firestore.dart';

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

  /// Id do documento: deterministico para o mesmo filme nao entrar duas vezes.
  String get docId => '${mediaType}_$tmdbId';

  bool get isMovie => mediaType == 'movie';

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
      );
}
