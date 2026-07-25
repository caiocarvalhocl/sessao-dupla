import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/providers/firebase_providers.dart';
import '../../../../core/providers/member_providers.dart';
import '../../data/watchlist_repository.dart';
import '../../domain/watch_item.dart';
import '../../domain/watch_progress.dart';
import 'progress_editor_sheet.dart';

/// Marcador compartilhado no card do item.
///
/// A regra de ouro e atrito: o caminho dominante ("assistimos mais um
/// episodio") custa UM toque. O formulario detalhado fica atras do icone de
/// ajuste. Se a interacao custar mais que isso, o campo nunca vai ser
/// preenchido e a feature morre sem ninguem perceber.
class ProgressTile extends ConsumerWidget {
  const ProgressTile({
    super.key,
    required this.item,
    this.episodesInCurrentSeason,
  });

  final WatchItem item;

  /// Vem da TMDB (`/tv/{id}` -> seasons -> episode_count). Serve para virar de
  /// temporada sozinho no "+1 ep". Opcional: sem isso o contador so incrementa.
  final int? episodesInCurrentSeason;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final progress = item.progress;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(
              switch (item.status) {
                WatchStatus.toWatch => Icons.play_circle_outline,
                WatchStatus.unfinished => Icons.pause_circle_outline,
                WatchStatus.watched => Icons.check_circle_outline,
              },
              size: 18,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                progress?.shortLabel() ?? 'Ainda não começamos',
                style: theme.textTheme.bodyMedium,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const Spacer(),
            if (item.isSeries && item.status != WatchStatus.watched)
              TextButton(
                onPressed: () => _advance(ref),
                child: const Text('+1 ep'),
              ),
            IconButton(
              tooltip: 'Ajustar marcador',
              icon: const Icon(Icons.tune, size: 18),
              onPressed: () => _edit(context, ref),
            ),
          ],
        ),
        if (progress?.updatedBy != null)
          _Authorship(uid: progress!.updatedBy!, at: progress.updatedAt),
      ],
    );
  }

  Future<void> _advance(WidgetRef ref) async {
    final uid = ref.read(authStateProvider).value?.uid;
    final coupleId = ref.read(coupleIdProvider);
    if (uid == null || coupleId == null) return;

    await ref.read(watchlistRepositoryProvider).advanceEpisode(
          coupleId: coupleId,
          docId: item.docId,
          uid: uid,
          current: item.progress,
          currentStatus: item.status,
          episodesInSeason: episodesInCurrentSeason,
        );
  }

  Future<void> _edit(BuildContext context, WidgetRef ref) async {
    final result = await showProgressEditor(
      context: context,
      isSeries: item.isSeries,
      current: item.progress,
    );
    if (result == null || !context.mounted) return;

    if (result.wouldRegressFrom(item.progress)) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Voltar o marcador?'),
          content: Text(
            'O marcador está em ${item.progress!.shortLabel()} e você está '
            'movendo para ${result.shortLabel()}.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Voltar mesmo assim'),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
    }

    final uid = ref.read(authStateProvider).value?.uid;
    final coupleId = ref.read(coupleIdProvider);
    if (uid == null || coupleId == null) return;

    await ref.read(watchlistRepositoryProvider).setProgress(
          coupleId: coupleId,
          docId: item.docId,
          uid: uid,
          progress: result,
          currentStatus: item.status,
        );
  }
}

class _Authorship extends ConsumerWidget {
  const _Authorship({required this.uid, this.at});

  final String uid;
  final DateTime? at;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final currentUid = ref.watch(authStateProvider).value?.uid;
    final name = ref.watch(memberProfileProvider(uid)).name;
    final who = uid == currentUid ? 'Você' : (name ?? 'Seu par');

    return Padding(
      padding: const EdgeInsets.only(left: 26, top: 2),
      child: Text(
        '$who marcou${at == null ? '' : ' ${_relative(at!)}'}',
        style: theme.textTheme.labelSmall
            ?.copyWith(color: theme.colorScheme.outline),
      ),
    );
  }

  String _relative(DateTime moment) {
    final diff = DateTime.now().difference(moment);
    if (diff.inMinutes < 1) return 'agora';
    if (diff.inMinutes < 60) return 'há ${diff.inMinutes}min';
    if (diff.inHours < 24) return 'há ${diff.inHours}h';
    if (diff.inDays == 1) return 'ontem';
    return 'há ${diff.inDays} dias';
  }
}
