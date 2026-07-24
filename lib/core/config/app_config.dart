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

  /// Client ID do tipo "Web" do projeto Firebase (client_type 3 no
  /// google-services.json). O google_sign_in no Android usa esse valor como
  /// `serverClientId` para pedir ao Credential Manager um idToken que o
  /// Firebase Auth aceite. Nao e segredo: ja vai compilado no app.
  static const googleServerClientId =
      '1030018755776-of8uhploqkajvcuvusg1qkb7k3d8uksa.apps.googleusercontent.com';

  /// Client ID do tipo "iOS" do mesmo projeto (igual ao `iosClientId` em
  /// firebase_options.dart). O google_sign_in no iOS exige esse valor: ou
  /// via `GIDClientID` no Info.plist, ou passado no `initialize`. Passamos
  /// no codigo tambem porque a falha, quando falta, e uma
  /// PlatformException opaca ("No active configuration") em tempo de
  /// execucao, sem nenhum aviso em tempo de compilacao. Tambem nao e
  /// segredo: vai compilado no app de qualquer forma.
  static const googleIosClientId =
      '1030018755776-jhs1q5bgtr35s2jc2rjc2qcrukojq8gu.apps.googleusercontent.com';

  static String? posterUrl(String? path) =>
      path == null || path.isEmpty ? null : '$tmdbImageBaseUrl$path';
}
