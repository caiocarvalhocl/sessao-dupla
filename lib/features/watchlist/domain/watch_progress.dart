import 'package:cloud_firestore/cloud_firestore.dart';

/// Marcador COMPARTILHADO de onde o casal parou.
///
/// NAO declara status proprio de proposito. O ciclo de vida do item ja e
/// WatchStatus (toWatch / unfinished / watched) em watch_item.dart, e ele
/// continua sendo a unica fonte de verdade. Este objeto responde "onde
/// exatamente", nao "em que fase".
///
/// [updatedBy] e [updatedAt] nao tornam o progresso individual: o marcador e
/// um so. Eles existem para a tela poder dizer "Fulana marcou ate o ep. 5, ha
/// 2 horas", que e o que da confianca no numero.
class WatchProgress {
  const WatchProgress({
    this.season,
    this.episode,
    this.positionMinutes,
    this.updatedBy,
    this.updatedAt,
  });

  /// Nulo quando o item e filme.
  final int? season;

  /// Nulo quando o item e filme.
  final int? episode;

  /// Minuto dentro do filme, ou dentro do episodio atual.
  final int? positionMinutes;

  final String? updatedBy;
  final DateTime? updatedAt;

  bool get isEmpty =>
      season == null && episode == null && (positionMinutes ?? 0) == 0;

  static WatchProgress? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final updatedAt = raw['updatedAt'];
    return WatchProgress(
      season: _int(raw['season']),
      episode: _int(raw['episode']),
      positionMinutes: _int(raw['positionMinutes']),
      updatedBy: raw['updatedBy'] as String?,
      updatedAt: updatedAt is Timestamp ? updatedAt.toDate() : null,
    );
  }

  static int? _int(Object? raw) => raw is num ? raw.toInt() : null;

  /// Ordem sobre (temporada, episodio, minuto).
  /// Negativo quando `this` esta ATRAS de [other].
  int compareTo(WatchProgress other) {
    final bySeason = (season ?? 0).compareTo(other.season ?? 0);
    if (bySeason != 0) return bySeason;
    final byEpisode = (episode ?? 0).compareTo(other.episode ?? 0);
    if (byEpisode != 0) return byEpisode;
    return (positionMinutes ?? 0).compareTo(other.positionMinutes ?? 0);
  }

  /// `true` quando gravar `this` faria o marcador andar para tras.
  ///
  /// Com escrita compartilhada e ultima-escrita-vence, alguem eventualmente vai
  /// puxar o marcador para tras sem querer. Avanco e o caminho default;
  /// retrocesso pede confirmacao.
  bool wouldRegressFrom(WatchProgress? current) {
    if (current == null || current.isEmpty) return false;
    return compareTo(current) < 0;
  }

  /// "T2 E5 - 23min" ou "45min".
  String shortLabel() {
    final buffer = StringBuffer();
    if (season != null && episode != null) buffer.write('T$season E$episode');
    final minutes = positionMinutes ?? 0;
    if (minutes > 0) {
      if (buffer.isNotEmpty) buffer.write(' - ');
      buffer.write('${minutes}min');
    }
    return buffer.isEmpty ? 'Sem marcador' : buffer.toString();
  }
}
