import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/app_config.dart';

/// Cliente Dio configurado para a TMDB. O token entra no header
/// Authorization como Bearer, padrao da API v4 da TMDB.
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
  return dio;
});
