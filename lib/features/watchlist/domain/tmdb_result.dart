/// Resultado da busca multi da TMDB (filmes e series).
class TmdbResult {
  const TmdbResult({
    required this.id,
    required this.mediaType,
    required this.title,
    this.posterPath,
    this.year,
    this.overview,
    this.voteAverage,
    this.genreIds = const [],
  });

  final int id;
  final String mediaType; // 'movie' | 'tv'
  final String title;
  final String? posterPath;
  final String? year;
  final String? overview;
  final double? voteAverage;
  final List<int> genreIds;

  static TmdbResult? fromMap(Map<String, dynamic> map) {
    final type = map['media_type'] as String?;
    if (type != 'movie' && type != 'tv') return null; // ignora pessoas etc.

    final title = (type == 'movie' ? map['title'] : map['name']) as String?;
    if (title == null || title.isEmpty) return null;

    final date =
        (type == 'movie' ? map['release_date'] : map['first_air_date'])
            as String?;

    return TmdbResult(
      id: (map['id'] as num).toInt(),
      mediaType: type!,
      title: title,
      posterPath: map['poster_path'] as String?,
      year: (date != null && date.length >= 4) ? date.substring(0, 4) : null,
      overview: map['overview'] as String?,
      voteAverage: (map['vote_average'] as num?)?.toDouble(),
      genreIds: (map['genre_ids'] as List<dynamic>?)
              ?.map((id) => (id as num).toInt())
              .toList() ??
          const [],
    );
  }
}
