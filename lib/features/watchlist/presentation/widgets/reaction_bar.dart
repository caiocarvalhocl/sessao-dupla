import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/providers/firebase_providers.dart';
import '../../../../core/providers/member_providers.dart';
import '../../../profile/presentation/widgets/member_avatar.dart';
import '../../data/watchlist_repository.dart';
import '../../domain/item_reaction.dart';
import '../../domain/watch_item.dart';
import 'reaction_picker_sheet.dart';

/// Mostra a reacao dos DOIS membros lado a lado.
///
/// Visibilidade e compartilhada (os dois veem tudo), autoria continua sendo de
/// cada um. Um emoji anonimo no card nao diria nada; o par avatar + emoji e a
/// informacao inteira.
class ReactionBar extends ConsumerWidget {
  const ReactionBar({super.key, required this.item});

  final WatchItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final currentUid = ref.watch(authStateProvider).value?.uid;
    final members = ref.watch(memberUidsProvider);
    if (members.isEmpty) return const SizedBox.shrink();

    // Depois de assistido o que interessa e o veredito; antes, a vontade.
    final isVerdictPhase = item.status == WatchStatus.watched;
    final source = isVerdictPhase ? item.verdicts : item.reactions;

    return Row(
      children: [
        for (final uid in members)
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: _Slot(
              uid: uid,
              reaction: source[uid],
              isMe: uid == currentUid,
              onTap: uid == currentUid && currentUid != null
                  ? () => _pick(context, ref, source[uid], isVerdictPhase)
                  : null,
            ),
          ),
        const Spacer(),
        if (isVerdictPhase)
          Text(
            'Veredito',
            style: theme.textTheme.labelSmall
                ?.copyWith(color: theme.colorScheme.outline),
          ),
      ],
    );
  }

  Future<void> _pick(
    BuildContext context,
    WidgetRef ref,
    ItemReaction? current,
    bool isVerdict,
  ) async {
    final picked = await showReactionPicker(
      context: context,
      current: current?.value,
      isVerdict: isVerdict,
    );
    if (picked == null) return;
    if (!picked.clear && picked.value == current?.value) return;

    final uid = ref.read(authStateProvider).value?.uid;
    final coupleId = ref.read(coupleIdProvider);
    if (uid == null || coupleId == null) return;

    await ref.read(watchlistRepositoryProvider).setReaction(
          coupleId: coupleId,
          docId: item.docId,
          uid: uid,
          value: picked.clear ? null : picked.value,
          isVerdict: isVerdict,
        );
  }
}

class _Slot extends StatelessWidget {
  const _Slot({
    required this.uid,
    required this.reaction,
    required this.isMe,
    this.onTap,
  });

  final String uid;
  final ItemReaction? reaction;
  final bool isMe;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(24),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          MemberAvatar(uid: uid, radius: 15, highlight: isMe),
          Positioned(
            right: -3,
            bottom: -3,
            child: Container(
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                color: theme.colorScheme.surface,
                shape: BoxShape.circle,
              ),
              child: Text(
                reaction?.value.emoji ?? (isMe ? '\u{2795}' : '\u{00B7}'),
                style: const TextStyle(fontSize: 11),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
