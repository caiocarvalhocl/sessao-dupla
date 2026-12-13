import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/providers/member_providers.dart';
import '../../data/avatar_repository.dart';
import 'avatar_viewer.dart';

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
    this.viewable = false,
    this.onEdit,
  });

  final String uid;
  final double radius;

  /// Marca visualmente "este e voce".
  final bool highlight;

  /// Torna o avatar tocavel: abre a foto em tela cheia, com zoom.
  ///
  /// [!] Fica DESLIGADO por padrao de proposito, por duas razoes. A primeira
  /// e o Hero: a tag deriva do uid, e no card da lista o mesmo uid aparece
  /// uma vez por item, o que estouraria com "multiple heroes that share the
  /// same tag". A segunda e o gesto: o card inteiro ja navega para o
  /// detalhe, e um alvo de 11 pixels de raio que faz outra coisa dentro dele
  /// e armadilha, nao recurso. Ligue apenas onde o avatar aparece uma vez e
  /// e grande o bastante para ser mirado, como na tela de perfil.
  final bool viewable;

  /// Acao de trocar a foto, oferecida dentro do visualizador. So faz sentido
  /// no proprio avatar; para o do parceiro fica nulo.
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final profile = ref.watch(memberProfileProvider(uid));
    final bytes = avatarBytes(profile.photoUrl);

    final initials = Text(
      profile.initials,
      style: theme.textTheme.titleMedium?.copyWith(
        color: theme.colorScheme.onPrimaryContainer,
        fontSize: radius * 0.8,
      ),
    );
    final avatar = CircleAvatar(
      radius: radius,
      backgroundColor: theme.colorScheme.primaryContainer,
      child: bytes == null
          ? initials
          : ClipOval(
              child: Image.memory(
                bytes,
                width: radius * 2,
                height: radius * 2,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => Center(child: initials),
              ),
            ),
    );

    final content = !highlight
        ? avatar
        : Container(
            padding: const EdgeInsets.all(2),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: theme.colorScheme.primary, width: 2),
            ),
            child: avatar,
          );

    if (!viewable) return content;

    return GestureDetector(
      onTap: () => showAvatarViewer(context: context, uid: uid, onEdit: onEdit),
      child: Hero(tag: avatarHeroTag(uid), child: content),
    );
  }
}
