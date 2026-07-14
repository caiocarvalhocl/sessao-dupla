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
