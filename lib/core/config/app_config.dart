/// Constantes de configuracao da TMDB.
///
/// O token NAO fica no codigo. Passe na hora de rodar/buildar:
///   flutter run --dart-define=TMDB_TOKEN=seu_token_aqui
class AppConfig {
  AppConfig._();

  static const tmdbBaseUrl = 'https://api.themoviedb.org/3';
  static const tmdbImageBaseUrl = 'https://image.tmdb.org/t/p/w500';

  /// Read Access Token (v4) da TMDB, injetado via --dart-define.
  static const tmdbToken = String.fromEnvironment('TMDB_TOKEN');

  /// Regiao usada no endpoint watch/providers.
  static const watchRegion = 'BR';

  /// Atribuicao obrigatoria da JustWatch. Deve aparecer em TODA tela que
  /// exibir disponibilidade de streaming, nao apenas num rodape generico.
  static const justWatchAttribution =
      'Disponibilidade de streaming fornecida por JustWatch';

  static String? posterUrl(String? path) =>
      path == null || path.isEmpty ? null : '$tmdbImageBaseUrl$path';
}
