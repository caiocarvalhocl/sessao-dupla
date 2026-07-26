import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/firebase_providers.dart';
import '../../auth/data/auth_repository.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../notifications/data/push_repository.dart';
import 'widgets/avatar_picker.dart';
import 'widgets/member_avatar.dart';

class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  Future<void> _editName(
    BuildContext context,
    WidgetRef ref,
    String current,
  ) async {
    final controller = TextEditingController(text: current);
    final newName = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Como quer ser chamado?'),
        content: TextField(
          controller: controller,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(hintText: 'Seu nome'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text.trim()),
            child: const Text('Salvar'),
          ),
        ],
      ),
    );
    if (newName == null || newName.isEmpty || newName == current) return;
    final user = ref.read(authStateProvider).value;
    if (user == null) return;
    await ref.read(authRepositoryProvider).updateName(
          uid: user.uid,
          name: newName,
          coupleId: ref.read(coupleIdProvider),
        );
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Agora você é $newName por aqui.')),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(authStateProvider).value;
    final push = ref.watch(pushSetupProvider);
    final couple = ref.watch(coupleDocProvider).value;
    final scheme = Theme.of(context).colorScheme;

    // O documento users/{uid} reage na hora a edicoes; o displayName do
    // Auth pode demorar um ciclo para refletir.
    final name = ref.watch(currentUserNameProvider) ?? 'Você';
    final memberIds =
        (couple?['members'] as List?)?.cast<String>() ?? const <String>[];
    final members = memberIds.isEmpty ? 1 : memberIds.length;
    final memberNames =
        (couple?['memberNames'] as Map?)?.cast<String, dynamic>() ?? {};

    // O nome do parceiro sai de memberNames porque as regras do Firestore
    // impedem ler users/{uid} de outra pessoa. Se ele foi gravado como
    // placeholder no pareamento, tratamos como ausente: o aparelho do
    // parceiro reescreve a entrada dele sozinho na proxima abertura
    // (memberNameSyncProvider).
    final partnerId = memberIds.where((id) => id != user?.uid).firstOrNull;
    final rawPartnerName = partnerId == null
        ? memberNames.entries
            .where((entry) => entry.key != user?.uid)
            .map((entry) => entry.value as String?)
            .firstOrNull
        : memberNames[partnerId] as String?;
    final partnerName = (rawPartnerName == null ||
            rawPartnerName.trim().isEmpty ||
            rawPartnerName.trim().toLowerCase() == 'alguém' ||
            rawPartnerName.trim().toLowerCase() == 'alguem')
        ? null
        : rawPartnerName.trim();
    final inviteCode = couple?['inviteCode'] as String? ?? '...';

    return Scaffold(
      appBar: AppBar(title: const Text('Perfil')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
        children: [
          Row(
            children: [
              // Substitui o CircleAvatar estatico que so mostrava a inicial.
              // O AvatarPicker ja embute o MemberAvatar, entao a inicial
              // continua sendo o estado vazio, agora tocavel.
              const AvatarPicker(radius: 28),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name,
                        style: Theme.of(context)
                            .textTheme
                            .titleLarge
                            ?.copyWith(fontWeight: FontWeight.w800)),
                    if (user?.email != null)
                      Text(user!.email!,
                          style: Theme.of(context)
                              .textTheme
                              .bodySmall
                              ?.copyWith(color: scheme.onSurfaceVariant)),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Editar nome',
                onPressed: () => _editName(context, ref, name),
                icon: const Icon(Icons.edit_rounded),
              ),
            ],
          ),
          const SizedBox(height: 24),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.favorite_rounded,
                          size: 18, color: scheme.primary),
                      const SizedBox(width: 8),
                      Text('Nosso casal',
                          style: Theme.of(context)
                              .textTheme
                              .titleMedium
                              ?.copyWith(fontWeight: FontWeight.w700)),
                    ],
                  ),
                  const SizedBox(height: 12),
                  // Antes aqui havia apenas a frase "Conectado com X". A foto
                  // e o nome ja estavam disponiveis de graca: o
                  // memberProfileProvider le couples/{id}.memberNames e
                  // memberPhotos, que o coupleDocProvider ja mantem por
                  // stream. Nao ha leitura nova nesta mudanca.
                  //
                  // O email do parceiro NAO aparece, e nao e esquecimento: as
                  // regras impedem ler users/{uid} do outro, e desnormalizar
                  // email no doc do casal expoe um dado mais sensivel que
                  // nome e foto sem melhorar a tela.
                  if (members >= 2 && partnerId != null)
                    Row(
                      children: [
                        MemberAvatar(uid: partnerId, radius: 22,
                            viewable: true),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                partnerName ?? 'Seu par',
                                style: Theme.of(context)
                                    .textTheme
                                    .titleSmall
                                    ?.copyWith(fontWeight: FontWeight.w700),
                              ),
                              Text(
                                partnerName != null
                                    ? 'A lista é de vocês dois.'
                                    : 'Assim que ele abrir o app, o nome e a '
                                        'foto aparecem aqui.',
                                style: Theme.of(context)
                                    .textTheme
                                    .bodySmall
                                    ?.copyWith(
                                      color: scheme.onSurfaceVariant,
                                    ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    )
                  // Casal completo mas sem saber qual uid e o do parceiro:
                  // acontece se o doc do casal estiver com members
                  // inconsistente. Mantem o texto antigo em vez de sumir com
                  // a informacao.
                  else if (members >= 2)
                    const Text('Vocês dois já estão conectados.')
                  else ...[
                    const Text(
                        'Ainda esperando seu par. Mande o código abaixo:'),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: SelectableText(
                            inviteCode,
                            style: Theme.of(context)
                                .textTheme
                                .headlineSmall
                                ?.copyWith(
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 5,
                                ),
                          ),
                        ),
                        IconButton.filledTonal(
                          tooltip: 'Copiar código',
                          onPressed: () async {
                            await Clipboard.setData(
                                ClipboardData(text: inviteCode));
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                    content: Text('Código copiado.')),
                              );
                            }
                          },
                          icon: const Icon(Icons.copy_rounded),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          _NotificationsCard(state: push, onRetry: () {
            ref.invalidate(pushSetupProvider);
          }),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Sobre',
                      style: Theme.of(context)
                          .textTheme
                          .titleMedium
                          ?.copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 12),
                  Text(
                    'Sessão Dupla é a watchlist compartilhada de vocês dois: '
                    'salve filmes e séries que quiserem assistir, acompanhem '
                    'o que já viram e decidam juntos o próximo.',
                    style: Theme.of(context)
                        .textTheme
                        .bodyMedium
                        ?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: 16),
                  // Aviso obrigatorio da TMDB, texto exigido pelos termos.
                  Text(
                    'This product uses the TMDB API but is not endorsed or '
                    'certified by TMDB.',
                    style: Theme.of(context)
                        .textTheme
                        .bodySmall
                        ?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Dados de filmes e séries: TMDB (The Movie Database). '
                    'Disponibilidade de streaming: JustWatch.',
                    style: Theme.of(context)
                        .textTheme
                        .bodySmall
                        ?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 24),
          OutlinedButton.icon(
            onPressed: () => ref.read(authControllerProvider.notifier).signOut(),
            icon: const Icon(Icons.logout_rounded),
            label: const Text('Sair da conta'),
          ),
        ],
      ),
    );
  }
}

/// Estado do push em linguagem de usuario. Existe porque uma falha de
/// permissao ou de registro do token e invisivel num app ja instalado, e
/// esse era exatamente o ponto cego do bug de notificacao.
class _NotificationsCard extends StatelessWidget {
  const _NotificationsCard({required this.state, required this.onRetry});

  final AsyncValue<PushState?> state;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    final (icon, title, detail) = switch (state) {
      AsyncLoading() => (
          Icons.hourglass_empty_rounded,
          'Notificações',
          'Verificando...',
        ),
      AsyncError(:final error) => (
          Icons.error_outline_rounded,
          'Notificações com problema',
          '$error',
        ),
      AsyncData(value: PushState.ok) => (
          Icons.notifications_active_rounded,
          'Notificações ativas',
          'Você é avisado quando seu par adicionar algo na lista.',
        ),
      AsyncData(value: PushState.denied) => (
          Icons.notifications_off_rounded,
          'Notificações bloqueadas',
          'O sistema está bloqueando os avisos. Libere em Configurações '
              'do Android, Apps, Sessão Dupla, Notificações.',
        ),
      AsyncData(value: PushState.noToken) => (
          Icons.cloud_off_rounded,
          'Aparelho não registrado',
          'O Firebase não conseguiu gerar o token deste aparelho. '
              'Verifique a conexão e os Serviços do Google Play.',
        ),
      AsyncData(value: PushState.noApns) => (
          Icons.phonelink_erase_rounded,
          'Registro da Apple incompleto',
          'O iPhone não completou o registro no serviço de push da Apple. '
              'Normalmente é o perfil de provisionamento do build, não o '
              'aparelho: gere uma build nova depois de recriar o perfil.',
        ),
      AsyncData(value: PushState.saveFailed) => (
          Icons.sync_problem_rounded,
          'Registro não salvo',
          'O token foi gerado mas não chegou ao servidor. Tente de novo.',
        ),
      _ => (
          Icons.notifications_none_rounded,
          'Notificações',
          'Ainda não configuradas.',
        ),
    };

    final isOk = state.value == PushState.ok;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon,
                    size: 18,
                    color: isOk ? scheme.primary : scheme.error),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(title,
                      style: Theme.of(context)
                          .textTheme
                          .titleMedium
                          ?.copyWith(fontWeight: FontWeight.w700)),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              detail,
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
            if (!isOk) ...[
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Tentar registrar de novo'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
