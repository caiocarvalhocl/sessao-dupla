import 'package:cloud_firestore/cloud_firestore.dart';

/// Conjunto FECHADO de reacoes.
///
/// O emoji e so representacao visual. O que vai para o Firestore e o `dbValue`,
/// que e consultavel e agregavel. Emoji livre geraria uma coluna com quarenta
/// simbolos distintos e nenhum significado computavel na hora de responder
/// "quais filmes nos dois amamos".
///
/// Mesma convencao de `dbValue` que voce ja usa em WatchStatus.
enum ReactionValue {
  loved('loved', '\u{1F60D}', 'Amei'),
  liked('liked', '\u{1F44D}', 'Curti'),
  curious('curious', '\u{1F440}', 'Fiquei curioso'),
  meh('meh', '\u{1F610}', 'Tanto faz'),
  sleepy('sleepy', '\u{1F634}', 'Sono na certa'),
  nope('nope', '\u{1F645}', 'Passo');

  const ReactionValue(this.dbValue, this.emoji, this.label);

  final String dbValue;
  final String emoji;
  final String label;

  static ReactionValue? fromDb(Object? raw) {
    if (raw is! String) return null;
    for (final value in ReactionValue.values) {
      if (value.dbValue == raw) return value;
    }
    // Build antigo lendo valor gravado por versao mais nova: degradar para
    // null e melhor do que estourar excecao no meio da lista.
    return null;
  }
}

/// Reacao de UM membro a UM item.
class ItemReaction {
  const ItemReaction({required this.value, this.at});

  final ReactionValue value;
  final DateTime? at;

  static ItemReaction? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final value = ReactionValue.fromDb(raw['value']);
    if (value == null) return null;
    final at = raw['at'];
    return ItemReaction(value: value, at: at is Timestamp ? at.toDate() : null);
  }

  /// Converte o mapa cru `{ uid: { value, at } }` do Firestore.
  static Map<String, ItemReaction> mapFrom(Object? raw) {
    if (raw is! Map) return const <String, ItemReaction>{};
    final result = <String, ItemReaction>{};
    raw.forEach((key, value) {
      final reaction = ItemReaction.fromMap(value);
      if (key is String && reaction != null) result[key] = reaction;
    });
    return result;
  }
}
