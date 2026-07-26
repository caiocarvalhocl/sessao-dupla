import 'package:cloud_firestore/cloud_firestore.dart';

/// Comentario livre de UM membro sobre UM item.
///
/// Convive com [ReactionValue] em vez de substituir. A reacao continua sendo
/// enum fechado porque e ela que responde "quais filmes nos dois amamos": um
/// texto livre nao e agregavel, e e exatamente por isso que ele nao pode
/// ocupar o lugar do enum. Sao dois dados de naturezas diferentes no mesmo
/// item, e cada um faz o que o outro nao faz.
///
/// Persistido em `comments.{uid}` (antes de assistir) e
/// `verdictComments.{uid}` (depois), pela mesma razao que separa `reactions`
/// de `verdicts`: "quero ver por causa do trailer" e "achei arrastado" sao
/// registros distintos, e juntar os dois apaga o historico de gosto.
class ItemComment {
  const ItemComment({required this.text, this.at});

  final String text;
  final DateTime? at;

  /// Limite de tamanho, contado em code points e nao em unidades UTF-16.
  ///
  /// [!] `String.length` em Dart conta unidades UTF-16, entao um emoji conta
  /// 2 e alguns contam 4 ou mais. Cortar por `length` partiria um par
  /// surrogado no meio e produziria um glifo quebrado na tela. Aqui o texto
  /// nunca e cortado: passar do limite apenas desabilita o botao de salvar,
  /// o que dispensa qualquer logica de truncagem segura.
  static const maxCharacters = 140;

  /// Contagem que a UI mostra e que [isWithinLimit] usa.
  ///
  /// `runes` conta code points. Uma sequencia com ZWJ (familia, bandeira,
  /// emoji com tom de pele) conta mais de um, entao o contador pode parecer
  /// generoso demais com quem abusa desses. Aceitei essa imprecisao: a
  /// alternativa correta seria contar grapheme clusters com o pacote
  /// `characters`, que exigiria uma dependencia declarada no pubspec para
  /// resolver um caso de borda que ninguem vai encontrar num comentario de
  /// filme.
  static int countOf(String text) => text.trim().runes.length;

  static bool isWithinLimit(String text) => countOf(text) <= maxCharacters;

  /// Texto vazio (ou so espaco) significa apagar, nao salvar em branco.
  static bool isEmpty(String text) => text.trim().isEmpty;

  static ItemComment? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final text = raw['text'];
    if (text is! String || text.trim().isEmpty) return null;
    final at = raw['at'];
    return ItemComment(
      text: text.trim(),
      at: at is Timestamp ? at.toDate() : null,
    );
  }

  /// Converte o mapa cru `{ uid: { text, at } }` do Firestore.
  static Map<String, ItemComment> mapFrom(Object? raw) {
    if (raw is! Map) return const <String, ItemComment>{};
    final result = <String, ItemComment>{};
    raw.forEach((key, value) {
      final comment = ItemComment.fromMap(value);
      if (key is String && comment != null) result[key] = comment;
    });
    return result;
  }
}
