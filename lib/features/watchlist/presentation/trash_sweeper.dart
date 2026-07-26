import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/firebase_providers.dart';
import '../data/watchlist_repository.dart';
import '../domain/watch_item.dart';

/// Apaga de verdade os itens que ja passaram da janela de desfazer.
///
/// Sem isto, exclusao logica vira vazamento: o item fica no banco para
/// sempre, invisivel na tela, sendo baixado em todo listener novo dos dois
/// aparelhos e inflando o cache offline. Como nao existe tela de lixeira
/// para esvaziar na mao, a limpeza precisa ser automatica.
///
/// Optei por limpeza no cliente em vez de Cloud Function agendada. A
/// funcao agendada seria mais elegante e correta em abstrato, mas exige
/// Cloud Scheduler, mais uma peca no deploy e mais uma coisa que pode
/// falhar em silencio, para resolver um problema que aparece quando a
/// pessoa abre o app, que e exatamente quando este codigo roda.
class TrashSweeper {
  TrashSweeper(this._ref);
  final Ref _ref;

  /// Janela de tolerancia entre a exclusao e o apagamento definitivo.
  ///
  /// O SnackBar de desfazer dura oito segundos, entao quinze minutos e
  /// folga generosa. A folga existe para o caso do app ser fechado (ou
  /// morto pelo sistema) com o SnackBar ainda na tela: ali o item ficaria
  /// na lixeira sem ninguem para apagar, e na proxima abertura esta
  /// varredura resolve.
  static const window = Duration(minutes: 15);

  /// Evita disparar varredura sobreposta. A stream da lista emite varias
  /// vezes em sequencia (cache primeiro, servidor depois, mais uma vez a
  /// cada escrita), e sem esta guarda cada emissao mandaria os mesmos
  /// deletes de novo.
  bool _running = false;

  Future<void> sweep(List<WatchItem> deleted) async {
    if (_running || deleted.isEmpty) return;

    final coupleId = _ref.read(coupleIdProvider);
    if (coupleId == null) return;

    final limit = DateTime.now().subtract(window);
    final expired = deleted
        .where((item) => item.deletedAt != null)
        .where((item) => item.deletedAt!.isBefore(limit))
        .toList();
    if (expired.isEmpty) return;

    _running = true;
    try {
      final repository = _ref.read(watchlistRepositoryProvider);
      // Sequencial, e nao em paralelo, de proposito: a lista de um casal
      // tem dezenas de itens, entao a lixeira nunca tem volume que
      // justifique paralelizar, e serial mantem o comportamento previsivel
      // se os dois aparelhos varrerem ao mesmo tempo.
      for (final item in expired) {
        await repository.purge(coupleId, item.docId);
      }
    } finally {
      _running = false;
    }
  }
}

final trashSweeperProvider =
    Provider<TrashSweeper>((ref) => TrashSweeper(ref));
