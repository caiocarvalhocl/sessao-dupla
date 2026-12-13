import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/providers/firebase_providers.dart';
import '../../../../core/providers/member_providers.dart';
import '../../../profile/presentation/widgets/member_avatar.dart';
import '../../data/watchlist_repository.dart';
import '../../domain/item_comment.dart';
import '../../domain/watch_item.dart';
import 'comment_editor_sheet.dart';

/// Comentarios livres dos dois membros, embaixo da barra de reacoes.
///
/// Segue a mesma troca de fase do [ReactionBar]: antes de assistir mostra o
/// mapa `comments`, depois mostra `verdictComments`. Sem isso, o comentario
/// que a pessoa escreveu por vontade ficaria na tela como se fosse a opiniao
/// dela sobre o filme que ja viu.
class CommentBlock extends ConsumerWidget {
  const CommentBlock({super.key, required this.item});

  final WatchItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final currentUid = ref.watch(authStateProvider).value?.uid;
    final members = ref.watch(memberUidsProvider);
    if (members.isEmpty || currentUid == null) return const SizedBox.shrink();

    final isVerdictPhase = item.status == WatchStatus.watched;
    final source = isVerdictPhase ? item.verdictComments : item.comments;

    final mine = source[currentUid];
    final others = <String, ItemComment>{
      for (final uid in members)
        if (uid != currentUid && source[uid] != null) uid: source[uid]!,
    };

    // Nada escrito por ninguem: mostra so o convite, discreto, para nao
    // encher o card de linha vazia.
    if (mine == null && others.isEmpty) {
      return Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: () => _edit(context, ref, null, isVerdictPhase),
          icon: const Icon(Icons.mode_comment_outlined, size: 16),
          label: Text(isVerdictPhase ? 'Comentar o que achou' : 'Comentar'),
          style: TextButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            visualDensity: VisualDensity.compact,
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final entry in others.entries)
          _Line(uid: entry.key, comment: entry.value, isMe: false),
        if (mine != null)
          _Line(
            uid: currentUid,
            comment: mine,
            isMe: true,
            onTap: () => _edit(context, ref, mine.text, isVerdictPhase),
          )
        else
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => _edit(context, ref, null, isVerdictPhase),
              icon: const Icon(Icons.mode_comment_outlined, size: 16),
              label: const Text('Responder'),
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                visualDensity: VisualDensity.compact,
              ),
            ),
          ),
        if (isVerdictPhase && (mine != null || others.isNotEmpty))
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              'Depois de assistir',
              style: theme.textTheme.labelSmall
                  ?.copyWith(color: theme.colorScheme.outline),
            ),
          ),
      ],
    );
  }

  Future<void> _edit(
    BuildContext context,
    WidgetRef ref,
    String? current,
    bool isVerdict,
  ) async {
    final edit = await showCommentEditor(
      context: context,
      itemTitle: item.title,
      isVerdict: isVerdict,
      current: current,
    );
    if (edit == null || edit.text?.trim() == current) return;

    final uid = ref.read(authStateProvider).value?.uid;
    final coupleId = ref.read(coupleIdProvider);
    if (uid == null || coupleId == null) return;

    await ref.read(watchlistRepositoryProvider).setComment(
          coupleId: coupleId,
          docId: item.docId,
          uid: uid,
          text: edit.text,
          isVerdict: isVerdict,
        );
  }
}

class _Line extends StatelessWidget {
  const _Line({
    required this.uid,
    required this.comment,
    required this.isMe,
    this.onTap,
  });

  final String uid;
  final ItemComment comment;
  final bool isMe;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // O avatar e o que diz de quem e o comentario. Texto solto no
            // card de um casal e ambiguo por definicao.
            MemberAvatar(uid: uid, radius: 11, highlight: isMe),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                comment.text,
                // Duas linhas no card e o suficiente para dar o recado sem
                // empurrar o proximo item para fora da tela. O texto inteiro
                // aparece na tela de detalhe.
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall,
              ),
            ),
            if (isMe) ...[
              const SizedBox(width: 4),
              Icon(
                Icons.edit_outlined,
                size: 13,
                color: theme.colorScheme.outline,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
