import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/firebase_providers.dart';
import '../data/tmdb_repository.dart';
import '../data/watchlist_repository.dart';
import '../domain/tmdb_result.dart';
import '../domain/watch_item.dart';

/// Lista do casal em tempo real: Firestore snapshots -> StreamProvider.
final watchlistProvider =
    StreamProvider.autoDispose<WatchlistSnapshot>((ref) {
  final coupleId = ref.watch(coupleIdProvider);
  if (coupleId == null) {
    return Stream.value((
      items: const <WatchItem>[],
      deleted: const <WatchItem>[],
      fromCache: false,
    ));
  }
  return ref.watch(watchlistRepositoryProvider).watch(coupleId);
});

/// Nomes dos generos da TMDB (cacheado enquanto o app estiver aberto).
final genresProvider = FutureProvider<Map<int, String>>((ref) {
  return ref.watch(tmdbRepositoryProvider).genres();
});

/// Texto de busca atual (Notifier manual, sem StateProvider legado).
class SearchQuery extends Notifier<String> {
  @override
  String build() => '';
  void set(String value) => state = value.trim();
}

final searchQueryProvider =
    NotifierProvider<SearchQuery, String>(SearchQuery.new);

/// Resultados da TMDB para o texto atual.
final searchResultsProvider =
    FutureProvider.autoDispose<List<TmdbResult>>((ref) async {
  final query = ref.watch(searchQueryProvider);
  if (query.length < 2) return const [];
  return ref.watch(tmdbRepositoryProvider).search(query);
});

/// Detalhes de um titulo (tela de detalhe).
final tmdbDetailsProvider = FutureProvider.autoDispose
    .family<Map<String, dynamic>, ({String type, int id})>((ref, args) {
  return ref.watch(tmdbRepositoryProvider).details(args.type, args.id);
});

/// Plataformas de streaming no Brasil (dados JustWatch via TMDB).
final watchProvidersProvider = FutureProvider.autoDispose
    .family<Map<String, dynamic>?, ({String type, int id})>((ref, args) {
  return ref.watch(tmdbRepositoryProvider).watchProviders(args.type, args.id);
});
