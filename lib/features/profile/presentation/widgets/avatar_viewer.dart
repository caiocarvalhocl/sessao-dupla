import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/providers/member_providers.dart';

/// Tag do Hero de um avatar. Precisa ser a MESMA no avatar pequeno e no
/// visualizador para a foto crescer no lugar em vez de piscar.
///
/// [!] Tag de Hero tem que ser unica DENTRO da tela. Como o uid entra na
/// tag, dois avatares da mesma pessoa na mesma tela quebram com "multiple
/// heroes that share the same tag". E por isso que o Hero so existe quando
/// `viewable` esta ligado, e por isso que ele fica desligado no card da
/// lista, onde o mesmo uid aparece uma vez por item.
String avatarHeroTag(String uid) => 'avatar-$uid';

/// Abre a foto em tela cheia, com zoom.
///
/// [onEdit] so e passado para a propria foto: e o que mantem "trocar foto"
/// alcancavel de dentro do visualizador, ja que a partir de agora tocar no
/// avatar abre a foto em vez do seletor.
Future<void> showAvatarViewer({
  required BuildContext context,
  required String uid,
  VoidCallback? onEdit,
}) {
  return Navigator.of(context).push(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => _AvatarViewer(uid: uid, onEdit: onEdit),
    ),
  );
}

class _AvatarViewer extends ConsumerWidget {
  const _AvatarViewer({required this.uid, this.onEdit});

  final String uid;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(memberProfileProvider(uid));
    final url = profile.photoUrl;

    return Scaffold(
      // Preto fixo, e nao a cor do tema: foto em tela cheia sobre fundo
      // claro fica com halo nas bordas e cansa a vista.
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        foregroundColor: Colors.white,
        elevation: 0,
        title: Text(profile.name ?? 'Foto'),
        actions: [
          if (onEdit != null)
            IconButton(
              tooltip: 'Trocar foto',
              icon: const Icon(Icons.photo_camera_outlined),
              onPressed: () {
                // Fecha primeiro: o seletor abre um sheet, e sheet por cima
                // de rota de tela cheia deixa o usuario com duas camadas
                // para desfazer depois de escolher a foto.
                //
                // O callback so dispara no frame seguinte porque abrir um
                // modal enquanto a rota ainda esta saindo e sorteio: o sheet
                // as vezes nasce preso a rota que esta morrendo e some
                // sozinho.
                final callback = onEdit!;
                Navigator.of(context).pop();
                WidgetsBinding.instance.addPostFrameCallback((_) => callback());
              },
            ),
        ],
      ),
      // Tocar fora da foto fecha, que e o gesto que todo mundo tenta antes
      // de procurar o X.
      body: GestureDetector(
        onTap: () => Navigator.of(context).pop(),
        child: Center(
          child: Hero(
            tag: avatarHeroTag(uid),
            child: url == null || url.isEmpty
                ? _EmptyState(initials: profile.initials)
                : InteractiveViewer(
                    minScale: 1,
                    maxScale: 4,
                    child: CachedNetworkImage(
                      imageUrl: url,
                      fit: BoxFit.contain,
                      placeholder: (_, __) => const SizedBox(
                        width: 32,
                        height: 32,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                      // A foto pode ter sido removida do Storage pelo outro
                      // aparelho enquanto esta tela estava aberta.
                      errorWidget: (_, __, ___) =>
                          _EmptyState(initials: profile.initials),
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

/// Sem foto: mostra as iniciais grandes em vez de um retangulo vazio, para
/// a tela nao parecer quebrada.
class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.initials});

  final String initials;

  @override
  Widget build(BuildContext context) {
    return CircleAvatar(
      radius: 90,
      backgroundColor: Colors.white12,
      child: Text(
        initials,
        style: const TextStyle(
          fontSize: 64,
          fontWeight: FontWeight.w700,
          color: Colors.white70,
        ),
      ),
    );
  }
}
