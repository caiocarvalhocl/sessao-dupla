import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/config/app_config.dart';
import '../../../core/providers/firebase_providers.dart';
import '../data/watchlist_repository.dart';
import '../domain/tmdb_result.dart';
import '../domain/watch_item.dart';
import 'watchlist_providers.dart';

class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key});

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  final _controller = TextEditingController();
  final _focus = FocusNode();
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    // canPop e lido no build, entao ganhar ou perder foco precisa
    // reconstruir a tela para o PopScope enxergar o estado novo.
    _focus.addListener(_onFocusChanged);
  }

  void _onFocusChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _focus.removeListener(_onFocusChanged);
    _focus.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    // setState para o botao de limpar aparecer/sumir junto com o texto.
    setState(() {});
    // Debounce: espera o usuario parar de digitar para nao chamar a TMDB
    // a cada tecla.
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), () {
      ref.read(searchQueryProvider.notifier).set(value);
    });
  }

  Future<void> _add(TmdbResult result) async {
    final coupleId = ref.read(coupleIdProvider);
    final user = ref.read(authStateProvider).value;
    if (coupleId == null || user == null) return;

    final item = WatchItem(
      tmdbId: result.id,
      mediaType: result.mediaType,
      title: result.title,
      posterPath: result.posterPath,
      year: result.year,
      addedBy: user.uid,
      addedByName: (ref.read(currentUserDocProvider).value?['name']
                  as String?) ??
              user.displayName ??
              'Alguém',
      genreIds: result.genreIds,
    );
    final outcome =
        await ref.read(watchlistRepositoryProvider).add(coupleId, item);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(_addMessage(outcome, result.title))),
    );
  }

  /// Tres desfechos, tres mensagens. Antes a tela dizia "entrou na lista"
  /// mesmo quando o item ja estava lá e nada era escrito.
  ///
  /// O caso `restored` precisa avisar que o item voltou como estava: se ele
  /// tinha sido excluido depois de marcado como "já vimos", ele volta assim,
  /// e sem a mensagem isso parece bug.
  String _addMessage(AddResult outcome, String title) => switch (outcome) {
        AddResult.added => '"$title" entrou na lista de vocês.',
        AddResult.alreadyInList => '"$title" já estava na lista de vocês.',
        AddResult.restored =>
          '"$title" voltou da lixeira, do jeito que estava.',
      };

  @override
  Widget build(BuildContext context) {
    final results = ref.watch(searchResultsProvider);
    final query = ref.watch(searchQueryProvider);
    final scheme = Theme.of(context).colorScheme;

    // A busca vive dentro de um StatefulShellRoute.indexedStack, que mantem
    // a aba montada mesmo quando ela sai da tela. Com o TextField ainda em
    // foco, o Flutter reabre a conexao com o teclado toda vez que o Android
    // tenta fecha-lo, e o teclado nunca some. Por isso o voltar precisa
    // primeiro tirar o foco, e so no segundo toque navegar.
    return PopScope(
      canPop: !_focus.hasFocus,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        _focus.unfocus();
      },
      child: Scaffold(
          appBar: AppBar(title: const Text('Buscar')),
          body: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                child: TextField(
                  controller: _controller,
                  focusNode: _focus,
                  onChanged: _onChanged,
                  textInputAction: TextInputAction.search,
                  onSubmitted: (_) => _focus.unfocus(),
                  // Tocar em qualquer lugar fora do campo fecha o teclado.
                  onTapOutside: (_) => _focus.unfocus(),
                  decoration: InputDecoration(
                    hintText: 'Buscar filme ou série...',
                    prefixIcon: const Icon(Icons.search_rounded),
                    suffixIcon: _controller.text.isEmpty
                        ? null
                        : IconButton(
                            icon: const Icon(Icons.close_rounded),
                            onPressed: () {
                              _controller.clear();
                              ref.read(searchQueryProvider.notifier).set('');
                              setState(() {});
                            },
                          ),
                  ),
                ),
              ),
              Expanded(
                child: results.when(
                  loading: () =>
                      const Center(child: CircularProgressIndicator()),
                  error: (error, _) => Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('$error', textAlign: TextAlign.center),
                          const SizedBox(height: 12),
                          TextButton.icon(
                            onPressed: () =>
                                ref.invalidate(searchResultsProvider),
                            icon: const Icon(Icons.refresh_rounded),
                            label: const Text('Tentar de novo'),
                          ),
                        ],
                      ),
                    ),
                  ),
                  data: (items) {
                    if (query.length < 2) {
                      return Center(
                        child: Text(
                          'Digite pelo menos 2 letras',
                          style: TextStyle(color: scheme.onSurfaceVariant),
                        ),
                      );
                    }
                    if (items.isEmpty) {
                      return Center(
                        child: Text(
                          'Nada encontrado para "$query"',
                          style: TextStyle(color: scheme.onSurfaceVariant),
                        ),
                      );
                    }
                    return ListView.separated(
                      // Arrastar a lista de resultados fecha o teclado.
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                      itemCount: items.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                      itemBuilder: (context, index) {
                        final result = items[index];
                        final posterUrl = AppConfig.posterUrl(result.posterPath);
                        return Card(
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            onTap: () => context.push(
                                '/details/${result.mediaType}/${result.id}'),
                            child: Padding(
                              padding: const EdgeInsets.all(10),
                              child: Row(
                                children: [
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(10),
                                    child: SizedBox(
                                      width: 48,
                                      height: 68,
                                      child: posterUrl == null
                                          ? Container(
                                              color:
                                                  scheme.surfaceContainerHighest,
                                              child: const Icon(
                                                  Icons.movie_outlined),
                                            )
                                          : CachedNetworkImage(
                                              imageUrl: posterUrl,
                                              fit: BoxFit.cover,
                                            ),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          result.title,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: Theme.of(context)
                                              .textTheme
                                              .titleSmall
                                              ?.copyWith(
                                                  fontWeight: FontWeight.w700),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          [
                                            result.mediaType == 'movie'
                                                ? 'Filme'
                                                : 'Série',
                                            if (result.year != null) result.year!,
                                          ].join(' · '),
                                          style: Theme.of(context)
                                              .textTheme
                                              .bodySmall
                                              ?.copyWith(
                                                  color:
                                                      scheme.onSurfaceVariant),
                                        ),
                                      ],
                                    ),
                                  ),
                                  IconButton.filledTonal(
                                    tooltip: 'Adicionar à lista',
                                    onPressed: () => _add(result),
                                    icon: const Icon(Icons.add_rounded),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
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