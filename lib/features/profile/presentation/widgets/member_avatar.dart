import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/providers/member_providers.dart';

/// Avatar de um membro, resolvido pelo uid a partir do doc do casal.
///
/// Usado na tela de perfil E no card de reacao, que e onde a foto deixa de ser
/// enfeite: e o que identifica de quem e cada emoji sem precisar de texto.
class MemberAvatar extends ConsumerWidget {
  const MemberAvatar({
    super.key,
    required this.uid,
    this.radius = 20,
    this.highlight = false,
  });

  final String uid;
  final double radius;

  /// Marca visualmente "este e voce".
  final bool highlight;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final profile = ref.watch(memberProfileProvider(uid));
    final url = profile.photoUrl;

    final avatar = url == null || url.isEmpty
        ? CircleAvatar(
            radius: radius,
            backgroundColor: theme.colorScheme.primaryContainer,
            child: Text(
              profile.initials,
              style: theme.textTheme.titleMedium?.copyWith(
                color: theme.colorScheme.onPrimaryContainer,
                fontSize: radius * 0.8,
              ),
            ),
          )
        : CircleAvatar(
            radius: radius,
            backgroundColor: theme.colorScheme.surfaceContainerHighest,
            // Nome de arquivo unico por upload, entao nao precisa de query
            // param de cache busting.
            backgroundImage: CachedNetworkImageProvider(url),
          );

    if (!highlight) return avatar;

    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: theme.colorScheme.primary, width: 2),
      ),
      child: avatar,
    );
  }
}
