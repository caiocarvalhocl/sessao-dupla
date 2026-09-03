import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../../../core/providers/firebase_providers.dart';
import '../../../core/widgets/justwatch_attribution.dart';
import '../data/watchlist_repository.dart';
import '../domain/watch_item.dart';
import 'watchlist_providers.dart';

class DetailsScreen extends ConsumerWidget {
  const DetailsScreen({
    super.key,
    required this.mediaType,
    required this.tmdbId,
  });

  final String mediaType;
  final int tmdbId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final args = (type: mediaType, id: tmdbId);
    final details = ref.watch(tmdbDetailsProvider(args));
    final providers = ref.watch(watchProvidersProvider(args));
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      body: details.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text('Não deu para carregar os detalhes.\n$error',
                  textAlign: TextAlign.center),
            ),
          ),
        ),
        data: (data) {
          final isMovie = mediaType == 'movie';
          final title =
              (isMovie ? data['title'] : data['name']) as String? ?? '';
          final date = (isMovie
              ? data['release_date']
              : data['first_air_date']) as String?;
          final year = (date != null && date.length >= 4)
              ? date.substring(0, 4)
              : null;
          final overview = data['overview'] as String? ?? '';
          final posterPath = data['poster_path'] as String?;
          final backdropUrl = AppConfig.posterUrl(
              data['backdrop_path'] as String? ?? posterPath);
          final rating = (data['vote_average'] as num?)?.toDouble();

          return CustomScrollView(
            slivers: [
              SliverAppBar(
                expandedHeight: 260,
                pinned: true,
                backgroundColor: Theme.of(context).scaffoldBackgroundColor,
                flexibleSpace: FlexibleSpaceBar(
                  background: backdropUrl == null
                      ? Container(color: scheme.surfaceContainerHighest)
                      : Stack(
                          fit: StackFit.expand,
                          children: [
                            CachedNetworkImage(
                              imageUrl: backdropUrl,
                              fit: BoxFit.cover,
                            ),
                            DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [
                                    Colors.transparent,
                                    Theme.of(context)
                                        .scaffoldBackgroundColor,
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                ),
              ),
              SliverToBoxAdapter(
                // O backdrop no SliverAppBar fica full-bleed de proposito;
                // so o texto abaixo precisa de limite de largura, senao a
                // sinopse vira uma linha so em janela larga de desktop.
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 640),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: Theme.of(context)
                                .textTheme
                                .headlineSmall
                                ?.copyWith(fontWeight: FontWeight.w800),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Chip(
                                label: Text(isMovie ? 'Filme' : 'Série'),
                                visualDensity: VisualDensity.compact,
                              ),
                              if (year != null)
                                Text(year,
                                    style: TextStyle(
                                        color: scheme.onSurfaceVariant)),
                              if (rating != null && rating > 0) ...[
                                Icon(Icons.star_rounded,
                                    size: 18, color: scheme.primary),
                                Text(rating.toStringAsFixed(1)),
                              ],
                            ],
                          ),
                          const SizedBox(height: 16),
                          FilledButton.icon(
                            onPressed: () async {
                              final coupleId = ref.read(coupleIdProvider);
                              final user = ref.read(authStateProvider).value;
                              if (coupleId == null || user == null) return;
                              final genreIds =
                                  ((data['genres'] as List<dynamic>?) ?? [])
                                      .map((genre) =>
                                          ((genre as Map<String, dynamic>)['id']
                                                  as num)
                                              .toInt())
                                      .toList();
                              final outcome = await ref
                                  .read(watchlistRepositoryProvider)
                                  .add(
                                    coupleId,
                                    WatchItem(
                                      tmdbId: tmdbId,
                                      mediaType: mediaType,
                                      title: title,
                                      posterPath: posterPath,
                                      year: year,
                                      addedBy: user.uid,
                                      addedByName: (ref
                                                  .read(currentUserDocProvider)
                                                  .value?['name']
                                              as String?) ??
                                          user.displayName ??
                                          'Alguém',
                                      genreIds: genreIds,
                                    ),
                                  );
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(switch (outcome) {
                                      AddResult.added =>
                                        '"$title" entrou na lista de vocês.',
                                      AddResult.alreadyInList =>
                                        '"$title" já estava na lista de vocês.',
                                      AddResult.restored =>
                                        '"$title" voltou da lixeira, '
                                            'do jeito que estava.',
                                    }),
                                  ),
                                );
                              }
                            },
                            icon: const Icon(Icons.favorite_rounded),
                            label: const Text('Adicionar à nossa lista'),
                          ),
                          if (overview.isNotEmpty) ...[
                            const SizedBox(height: 24),
                            Text('Sinopse',
                                style: Theme.of(context)
                                    .textTheme
                                    .titleMedium
                                    ?.copyWith(fontWeight: FontWeight.w700)),
                            const SizedBox(height: 8),
                            Text(
                              overview,
                              style: Theme.of(context)
                                  .textTheme
                                  .bodyMedium
                                  ?.copyWith(
                                      color: scheme.onSurfaceVariant,
                                      height: 1.5),
                            ),
                          ],
                          const SizedBox(height: 24),
                          Text('Onde assistir',
                              style: Theme.of(context)
                                  .textTheme
                                  .titleMedium
                                  ?.copyWith(fontWeight: FontWeight.w700)),
                          const SizedBox(height: 12),
                          _ProvidersSection(providers: providers),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _ProvidersSection extends StatelessWidget {
  const _ProvidersSection({required this.providers});
  final AsyncValue<Map<String, dynamic>?> providers;

  static const _labels = {
    'flatrate': 'Streaming',
    'rent': 'Alugar',
    'buy': 'Comprar',
  };

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return providers.when(
      loading: () => const Padding(
        padding: EdgeInsets.symmetric(vertical: 16),
        child: Center(child: CircularProgressIndicator()),
      ),
      error: (_, _) =>
          const Text('Não deu para carregar a disponibilidade agora.'),
      data: (region) {
        final sections = <Widget>[];
        if (region != null) {
          for (final entry in _labels.entries) {
            final list = region[entry.key] as List<dynamic>?;
            if (list == null || list.isEmpty) continue;
            sections.add(Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(entry.value,
                      style: Theme.of(context)
                          .textTheme
                          .labelLarge
                          ?.copyWith(color: scheme.onSurfaceVariant)),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      for (final provider in list)
                        _ProviderLogo(
                          name: provider['provider_name'] as String? ?? '',
                          logoPath: provider['logo_path'] as String?,
                        ),
                    ],
                  ),
                ],
              ),
            ));
          }
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (sections.isEmpty)
              Text(
                'Nenhuma plataforma disponível no Brasil por enquanto.',
                style: TextStyle(color: scheme.onSurfaceVariant),
              )
            else
              ...sections,
            const SizedBox(height: 4),
            // Obrigatorio: atribuicao JustWatch em toda tela com
            // disponibilidade de streaming.
            const JustWatchAttribution(),
          ],
        );
      },
    );
  }
}

class _ProviderLogo extends StatelessWidget {
  const _ProviderLogo({required this.name, this.logoPath});
  final String name;
  final String? logoPath;

  @override
  Widget build(BuildContext context) {
    final url = AppConfig.posterUrl(logoPath);
    return Tooltip(
      message: name,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: SizedBox(
          width: 46,
          height: 46,
          child: url == null
              ? ColoredBox(
                  color:
                      Theme.of(context).colorScheme.surfaceContainerHighest,
                  child: Center(
                    child: Text(name.isEmpty ? '?' : name[0]),
                  ),
                )
              : CachedNetworkImage(imageUrl: url, fit: BoxFit.cover),
        ),
      ),
    );
  }
}