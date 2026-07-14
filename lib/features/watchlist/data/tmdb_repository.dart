import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../../../core/network/dio_client.dart';
import '../domain/tmdb_result.dart';

class TmdbRepository {
  TmdbRepository(this._dio);
  final Dio _dio;

  /// Converte falhas do Dio no TmdbApiException amigavel do interceptor,
  /// para as telas exibirem `$error` sem o ruido do DioException.
  Future<T> _guard<T>(Future<T> Function() run) async {
    try {
      return await run();
    } on DioException catch (exception) {
      final inner = exception.error;
      throw inner is TmdbApiException
          ? inner
          : const TmdbApiException('Não deu para falar com a TMDB agora.');
    }
  }

  /// Busca filmes e series de uma vez (endpoint multi).
  Future<List<TmdbResult>> search(String query) => _guard(() async {
    final response = await _dio.get(
      '/search/multi',
      queryParameters: {
        'query': query,
        'language': 'pt-BR',
        'include_adult': false,
      },
    );
    final results = (response.data['results'] as List<dynamic>? ?? []);
    return results
        .map((raw) => TmdbResult.fromMap(raw as Map<String, dynamic>))
        .whereType<TmdbResult>()
        .toList();
  });

  /// Mapa id -> nome de genero, filmes e series juntos, em pt-BR.
  /// A TMDB usa os mesmos ids nos dois catalogos quando o genero coincide.
  Future<Map<int, String>> genres() => _guard(() async {
    final responses = await Future.wait([
      _dio.get('/genre/movie/list', queryParameters: {'language': 'pt-BR'}),
      _dio.get('/genre/tv/list', queryParameters: {'language': 'pt-BR'}),
    ]);
    final map = <int, String>{};
    for (final response in responses) {
      for (final genre
          in (response.data['genres'] as List<dynamic>? ?? [])) {
        map[((genre as Map<String, dynamic>)['id'] as num).toInt()] =
            genre['name'] as String;
      }
    }
    return map;
  });

  /// Detalhes de um filme ('movie') ou serie ('tv').
  Future<Map<String, dynamic>> details(String mediaType, int id) =>
      _guard(() async {
    final response = await _dio.get(
      '/$mediaType/$id',
      queryParameters: {'language': 'pt-BR'},
    );
    return response.data as Map<String, dynamic>;
  });

  /// Plataformas de streaming na regiao configurada (dados JustWatch via
  /// TMDB). Retorna o bloco do pais, ex.: {link, flatrate: [...], rent: [...]}.
  Future<Map<String, dynamic>?> watchProviders(
    String mediaType,
    int id,
  ) => _guard(() async {
    final response = await _dio.get('/$mediaType/$id/watch/providers');
    final results = response.data['results'] as Map<String, dynamic>? ?? {};
    return results[AppConfig.watchRegion] as Map<String, dynamic>?;
  });
}

final tmdbRepositoryProvider = Provider<TmdbRepository>(
  (ref) => TmdbRepository(ref.watch(dioProvider)),
);
