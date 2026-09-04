import 'dart:math';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/config/app_config.dart';
import '../../../core/providers/firebase_providers.dart';
import '../data/tmdb_repository.dart';
import '../data/watchlist_repository.dart';
import '../domain/watch_item.dart';
import 'trash_sweeper.dart';
import 'watchlist_providers.dart';
import 'widgets/comment_block.dart';
import 'widgets/progress_tile.dart';
import 'widgets/reaction_bar.dart';

class WatchlistScreen extends ConsumerStatefulWidget {
  const WatchlistScreen({super.key});

  @override
  ConsumerState<WatchlistScreen> createState() => _WatchlistScreenState();
}

class _WatchlistScreenState extends ConsumerState<WatchlistScreen> {
  WatchStatus _filter = WatchStatus.toWatch;
  String? _mediaType; // null = tudo, 'movie' ou 'tv'
  int? _genreId; // null = todos os generos
  final _searchController = TextEditingController();
  final _searchFocus = FocusNode();
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    // canPop e lido no build, entao ganhar ou perder foco precisa
    // reconstruir a tela para o PopScope enxergar o estado novo. Mesmo
    // comportamento da busca (search_screen.dart).
    _searchFocus.addListener(_onSearchFocusChanged);
  }

  void _onSearchFocusChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _searchFocus.removeListener(_onSearchFocusChanged);
    _searchFocus.dispose();
    _searchController.dispose();
    super.dispose();
  }

  /// So entram no sorteio itens com alguma plataforma de streaming por
  /// assinatura (bloco `flatrate` da TMDB/JustWatch) na regiao do casal.
  /// So dar para alugar ou comprar nao conta: ninguem quer que o sorteio
  /// mande pagar por um filme quando a ideia e so escolher o que ja da
  /// para assistir com o que os dois ja pagam.
  Future<bool> _hasStreaming(WatchItem item) async {
    try {
      final providers = await ref
          .read(tmdbRepositoryProvider)
          .watchProviders(item.mediaType, item.tmdbId);
      final flatrate = providers?['flatrate'] as List<dynamic>?;
      return flatrate != null && flatrate.isNotEmpty;
    } catch (_) {
      // Sem info de disponibilidade, fica de fora do sorteio.
      return false;
    }
  }

  Future<void> _spinRoulette() async {
    final snap = ref.read(watchlistProvider).value;
    final pool = (snap?.items ?? const <WatchItem>[])
        .where((item) => item.status == WatchStatus.toWatch)
        .where(
            (item) => _mediaType == null || item.mediaType == _mediaType)
        .where(
            (item) => _genreId == null || item.genreIds.contains(_genreId))
        .toList();
    if (pool.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Nada na fila para sortear com esses filtros.'),
        ),
      );
      return;
    }

    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (context) => const AlertDialog(
        content: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(),
            SizedBox(width: 20),
            Expanded(child: Text('Vendo o que dá para assistir agora...')),
          ],
        ),
      ),
    );

    final flags = await Future.wait(pool.map(_hasStreaming));
    final streamable = [
      for (var i = 0; i < pool.length; i++)
        if (flags[i]) pool[i],
    ];

    if (!mounted) return;
    Navigator.of(context, rootNavigator: true).pop();

    if (streamable.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
              'Nada com streaming disponível pra sortear agora — só alugar/comprar ou nada por perto.'),
        ),
      );
      return;
    }

    showDialog<void>(
      context: context,
      builder: (context) => _RouletteDialog(pool: streamable),
    );
  }

  Widget _buildFilterChips(List<WatchItem> statusItems) {
    final genreNames = ref.watch(genresProvider).value ?? const <int, String>{};
    final availableGenres = <int>{
      for (final item in statusItems) ...item.genreIds,
    }.toList()
      ..sort((a, b) =>
          (genreNames[a] ?? '$a').compareTo(genreNames[b] ?? '$b'));

    Widget chip({
      required String label,
      required bool selected,
      required VoidCallback onTap,
    }) =>
        Padding(
          padding: const EdgeInsets.only(right: 8),
          child: FilterChip(
            label: Text(label),
            selected: selected,
            showCheckmark: false,
            onSelected: (_) => onTap(),
          ),
        );

    return SizedBox(
      height: 40,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        children: [
          chip(
            label: 'Filmes',
            selected: _mediaType == 'movie',
            onTap: () => setState(() =>
                _mediaType = _mediaType == 'movie' ? null : 'movie'),
          ),
          chip(
            label: 'Séries',
            selected: _mediaType == 'tv',
            onTap: () =>
                setState(() => _mediaType = _mediaType == 'tv' ? null : 'tv'),
          ),
          if (availableGenres.isNotEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 4),
              child: VerticalDivider(width: 8, indent: 8, endIndent: 8),
            ),
          for (final id in availableGenres)
            chip(
              label: genreNames[id] ?? 'Gênero $id',
              selected: _genreId == id,
              onTap: () =>
                  setState(() => _genreId = _genreId == id ? null : id),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final watchlist = ref.watch(watchlistProvider);

    // Limpeza da lixeira ancorada na propria lista: sempre que a stream
    // emite, os itens que passaram da janela de desfazer sao apagados de
    // verdade. O sweeper tem guarda interna contra disparo sobreposto,
    // porque a stream emite varias vezes seguidas (cache, servidor, e mais
    // uma a cada escrita).
    ref.listen<AsyncValue<WatchlistSnapshot>>(watchlistProvider,
        (previous, next) {
      final deleted = next.value?.deleted;
      if (deleted == null || deleted.isEmpty) return;
      ref.read(trashSweeperProvider).sweep(deleted);
    });

    return PopScope(
      // Mesmo truque da busca (search_screen.dart): com o campo ainda em
      // foco, voltar so fecha o teclado; o segundo toque e que navega.
      canPop: !_searchFocus.hasFocus,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        _searchFocus.unfocus();
      },
      child: Scaffold(
      appBar: AppBar(
        title: const Text('Nossa lista'),
        actions: [
          IconButton(
            tooltip: 'O que ver hoje?',
            onPressed: _spinRoulette,
            icon: const Icon(Icons.casino_rounded),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => context.go('/search'),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Adicionar'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: TextField(
              controller: _searchController,
              focusNode: _searchFocus,
              textInputAction: TextInputAction.search,
              onChanged: (value) =>
                  setState(() => _searchQuery = value.trim().toLowerCase()),
              onSubmitted: (_) => _searchFocus.unfocus(),
              // Sem isto o teclado (e o foco) fica preso no campo mesmo
              // tocando em outro lugar da tela.
              onTapOutside: (_) => _searchFocus.unfocus(),
              decoration: InputDecoration(
                hintText: 'Buscar na lista...',
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: _searchQuery.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () => setState(() {
                          _searchController.clear();
                          _searchQuery = '';
                        }),
                      ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: SegmentedButton<WatchStatus>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(
                  value: WatchStatus.toWatch,
                  label: Text('Para ver'),
                ),
                ButtonSegment(
                  value: WatchStatus.unfinished,
                  label: Text('Não terminamos'),
                ),
                ButtonSegment(
                  value: WatchStatus.watched,
                  label: Text('Já vimos'),
                ),
              ],
              selected: {_filter},
              onSelectionChanged: (selection) =>
                  setState(() => _filter = selection.first),
            ),
          ),
          Expanded(
            child: watchlist.when(
              loading: () =>
                  const Center(child: CircularProgressIndicator()),
              error: (error, _) => Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text('Não deu para carregar a lista.\n$error',
                      textAlign: TextAlign.center),
                ),
              ),
              data: (snap) {
                final statusItems = snap.items
                    .where((item) => item.status == _filter)
                    .toList();
                final filtered = statusItems
                    .where((item) =>
                        _mediaType == null || item.mediaType == _mediaType)
                    .where((item) =>
                        _genreId == null || item.genreIds.contains(_genreId))
                    .where((item) =>
                        _searchQuery.isEmpty ||
                        item.title.toLowerCase().contains(_searchQuery))
                    .toList();
                final content = filtered.isEmpty
                    ? (statusItems.isEmpty
                        ? _EmptyState(filter: _filter)
                        : Center(
                            child: Text(
                              _searchQuery.isEmpty
                                  ? 'Nada com esses filtros por aqui.'
                                  : 'Nenhum título encontrado para "$_searchQuery".',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurfaceVariant),
                            ),
                          ))
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 96),
                        itemCount: filtered.length,
                        separatorBuilder: (_, _) =>
                            const SizedBox(height: 12),
                        itemBuilder: (context, index) =>
                            _WatchItemCard(item: filtered[index]),
                      );
                return Column(
                  children: [
                    if (snap.fromCache) const _OfflineBanner(),
                    _buildFilterChips(statusItems),
                    const SizedBox(height: 8),
                    Expanded(child: content),
                  ],
                );
              },
            ),
          ),
        ],
      ),
      ),
    );
  }
}

class _WatchItemCard extends ConsumerWidget {
  const _WatchItemCard({required this.item});
  final WatchItem item;

  static const _statusIcons = {
    WatchStatus.toWatch: Icons.schedule_rounded,
    WatchStatus.unfinished: Icons.pause_circle_outline_rounded,
    WatchStatus.watched: Icons.check_circle_rounded,
  };

  static const _statusLabels = {
    WatchStatus.toWatch: 'Para ver',
    WatchStatus.unfinished: 'Não terminamos',
    WatchStatus.watched: 'Já vimos',
  };

  /// Manda para a lixeira e oferece o desfazer na hora.
  ///
  /// A exclusao e logica, entao o desfazer aqui NAO e um cancelamento de
  /// operacao pendente: o item ja saiu da lista dos dois, e o botao o traz
  /// de volta com reacoes e progresso intactos. Isso e o que faz o desfazer
  /// continuar funcionando mesmo se a escrita ja tiver chegado no servidor.
  Future<void> _removeWithUndo(BuildContext context, WidgetRef ref) async {
    final coupleId = ref.read(coupleIdProvider);
    if (coupleId == null) return;

    final repository = ref.read(watchlistRepositoryProvider);
    final messenger = ScaffoldMessenger.of(context);

    await repository.remove(coupleId, item.docId);

    // Sem isto, excluir tres itens em sequencia empilha tres SnackBars e o
    // usuario ve o desfazer do primeiro depois de ja ter excluido o
    // terceiro.
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text('"${item.title}" saiu da lista.'),
        duration: const Duration(seconds: 8),
        action: SnackBarAction(
          label: 'Desfazer',
          onPressed: () => repository.restore(coupleId, item.docId),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final posterUrl = AppConfig.posterUrl(item.posterPath);

    return Dismissible(
      key: ValueKey(item.docId),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 24),
        decoration: BoxDecoration(
          color: scheme.errorContainer,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Icon(Icons.delete_outline_rounded,
            color: scheme.onErrorContainer),
      ),
      onDismissed: (_) => _removeWithUndo(context, ref),
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () =>
              context.push('/details/${item.mediaType}/${item.tmdbId}'),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
              Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: SizedBox(
                      width: 56,
                      height: 80,
                      child: posterUrl == null
                          ? Container(
                              color: scheme.surfaceContainerHighest,
                              child: const Icon(Icons.movie_outlined),
                            )
                          : CachedNetworkImage(
                              imageUrl: posterUrl,
                              fit: BoxFit.cover,
                              placeholder: (_, _) => Container(
                                  color: scheme.surfaceContainerHighest),
                              errorWidget: (_, _, _) => Container(
                                color: scheme.surfaceContainerHighest,
                                child: const Icon(Icons.broken_image_outlined),
                              ),
                            ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context)
                              .textTheme
                              .titleMedium
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          [
                            item.isMovie ? 'Filme' : 'Série',
                            if (item.year != null) item.year!,
                          ].join(' · '),
                          style: Theme.of(context)
                              .textTheme
                              .bodySmall
                              ?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Por ${item.addedByName}',
                          style: Theme.of(context)
                              .textTheme
                              .bodySmall
                              ?.copyWith(color: scheme.primary),
                        ),
                      ],
                    ),
                  ),
                  PopupMenuButton<WatchStatus>(
                    tooltip: 'Mudar situação',
                    icon: Icon(
                      _statusIcons[item.status],
                      color: item.status == WatchStatus.watched
                          ? scheme.primary
                          : null,
                    ),
                    onSelected: (status) {
                      final coupleId = ref.read(coupleIdProvider);
                      if (coupleId != null) {
                        ref
                            .read(watchlistRepositoryProvider)
                            .setStatus(coupleId, item.docId, status);
                      }
                    },
                    itemBuilder: (context) => [
                      for (final status in WatchStatus.values)
                        PopupMenuItem(
                          value: status,
                          enabled: status != item.status,
                          child: Row(
                            children: [
                              Icon(_statusIcons[status], size: 20),
                              const SizedBox(width: 10),
                              Text(_statusLabels[status]!),
                            ],
                          ),
                        ),
                    ],
                  ),
                ],
              ),
                // Reacoes e progresso ficam empilhados ABAIXO da Row,
                // e nao dentro dela: ali competiriam por largura com o
                // poster e o titulo e quebrariam em tela estreita.
                const Divider(height: 20),
                ReactionBar(item: item),
                CommentBlock(item: item),
                // ProgressTile so para serie: filme nao tem episodio, e
                // "onde paramos" em minuto de filme e campo que ninguem
                // preenche.
                if (item.isSeries) ...[
                  const SizedBox(height: 4),
                  ProgressTile(item: item),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Sorteia um item da fila "Para ver". A segunda dor classica do casal
/// depois de "esqueci o nome do filme": "nao sei, escolhe voce".
class _RouletteDialog extends StatefulWidget {
  const _RouletteDialog({required this.pool});
  final List<WatchItem> pool;

  @override
  State<_RouletteDialog> createState() => _RouletteDialogState();
}

class _RouletteDialogState extends State<_RouletteDialog> {
  final _random = Random();
  late WatchItem _pick = widget.pool[_random.nextInt(widget.pool.length)];

  void _again() {
    if (widget.pool.length < 2) return;
    setState(() {
      WatchItem next;
      do {
        next = widget.pool[_random.nextInt(widget.pool.length)];
      } while (next.docId == _pick.docId);
      _pick = next;
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final posterUrl = AppConfig.posterUrl(_pick.posterPath);

    return AlertDialog(
      title: const Text('Hoje vocês assistem...'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: SizedBox(
              width: 140,
              height: 200,
              child: posterUrl == null
                  ? Container(
                      color: scheme.surfaceContainerHighest,
                      child: const Icon(Icons.movie_outlined, size: 40),
                    )
                  : CachedNetworkImage(imageUrl: posterUrl, fit: BoxFit.cover),
            ),
          ),
          const SizedBox(height: 14),
          Text(
            _pick.title,
            textAlign: TextAlign.center,
            style: Theme.of(context)
                .textTheme
                .titleMedium
                ?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          Text(
            [
              _pick.isMovie ? 'Filme' : 'Série',
              if (_pick.year != null) _pick.year!,
            ].join(' · '),
            style: Theme.of(context)
                .textTheme
                .bodySmall
                ?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ],
      ),
      actions: [
        TextButton.icon(
          onPressed: widget.pool.length < 2 ? null : _again,
          icon: const Icon(Icons.casino_rounded),
          label: const Text('Sortear de novo'),
        ),
        FilledButton(
          onPressed: () {
            Navigator.of(context).pop();
            context.push('/details/${_pick.mediaType}/${_pick.tmdbId}');
          },
          child: const Text('Ver detalhes'),
        ),
      ],
    );
  }
}

class _OfflineBanner extends StatelessWidget {
  const _OfflineBanner();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(Icons.cloud_off_rounded,
              size: 18, color: scheme.onSurfaceVariant),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Sem conexão agora. Mostrando a lista salva no aparelho; '
              'mudanças sincronizam quando a internet voltar.',
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.filter});
  final WatchStatus filter;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (icon, message) = switch (filter) {
      WatchStatus.toWatch => (
          Icons.theaters_outlined,
          'A lista de vocês começa aqui.\nAchou um filme interessante? Adiciona antes de esquecer.',
        ),
      WatchStatus.unfinished => (
          Icons.pause_circle_outline_rounded,
          'Nada pela metade.\nQuando dormirem no meio de um filme, ele aparece aqui.',
        ),
      WatchStatus.watched => (
          Icons.check_circle_outline_rounded,
          'Nada assistido ainda.\nBora mudar isso hoje?',
        ),
    };

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 56, color: scheme.onSurfaceVariant),
            const SizedBox(height: 16),
            Text(
              message,
              textAlign: TextAlign.center,
              style: Theme.of(context)
                  .textTheme
                  .bodyLarge
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}
