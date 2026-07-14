import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/app_config.dart';

/// Erro amigavel da camada TMDB. O toString e a propria mensagem, entao
/// as telas podem exibir `$error` direto.
class TmdbApiException implements Exception {
  const TmdbApiException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Cliente Dio configurado para a TMDB, com tratamento das limitacoes da
/// API: token ausente/invalido, limite de requisicoes (429 com uma nova
/// tentativa automatica) e falhas de rede.
final dioProvider = Provider<Dio>((ref) {
  final dio = Dio(
    BaseOptions(
      baseUrl: AppConfig.tmdbBaseUrl,
      headers: {
        'Authorization': 'Bearer ${AppConfig.tmdbToken}',
        'accept': 'application/json',
      },
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 15),
    ),
  );

  dio.interceptors.add(
    InterceptorsWrapper(
      onRequest: (options, handler) {
        if (AppConfig.tmdbToken.isEmpty) {
          return handler.reject(
            DioException(
              requestOptions: options,
              error: const TmdbApiException(
                'Token da TMDB ausente. Rode o app com '
                '--dart-define=TMDB_TOKEN=seu_token.',
              ),
            ),
          );
        }
        handler.next(options);
      },
      onError: (exception, handler) async {
        final response = exception.response;

        // Limite de requisicoes: espera o que o header pedir (com teto)
        // e tenta UMA vez de novo antes de desistir.
        if (response?.statusCode == 429 &&
            exception.requestOptions.extra['retried'] != true) {
          final wait = int.tryParse(
                response?.headers.value('retry-after') ?? '',
              ) ??
              1;
          await Future<void>.delayed(Duration(seconds: wait.clamp(1, 3)));
          try {
            exception.requestOptions.extra['retried'] = true;
            final retry = await dio.fetch<dynamic>(exception.requestOptions);
            return handler.resolve(retry);
          } on DioException {
            // cai no tratamento generico abaixo
          }
        }

        handler.next(
          DioException(
            requestOptions: exception.requestOptions,
            response: response,
            type: exception.type,
            error: TmdbApiException(_friendlyMessage(exception)),
          ),
        );
      },
    ),
  );

  return dio;
});

String _friendlyMessage(DioException exception) {
  final status = exception.response?.statusCode;
  if (status == 401) {
    return 'A TMDB recusou o token. Confere o valor passado em '
        '--dart-define=TMDB_TOKEN.';
  }
  if (status == 429) {
    return 'Muitas buscas em pouco tempo. Espera alguns segundos e tenta '
        'de novo.';
  }
  if (status == 404) {
    return 'A TMDB não encontrou esse título.';
  }
  switch (exception.type) {
    case DioExceptionType.connectionTimeout:
    case DioExceptionType.receiveTimeout:
    case DioExceptionType.sendTimeout:
    case DioExceptionType.connectionError:
      return 'Sem conexão com a TMDB agora. Confere a internet e tenta '
          'de novo.';
    default:
      final inner = exception.error;
      if (inner is TmdbApiException) return inner.message;
      return status != null
          ? 'A TMDB respondeu com erro $status.'
          : 'Não deu para falar com a TMDB agora.';
  }
}
