import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/auth_repository.dart';
import 'auth_controller.dart';

/// Depois do login, cada um dos dois escolhe: criar o espaco do casal (gera
/// o codigo) ou entrar com o codigo que recebeu do par.
class PairingScreen extends ConsumerStatefulWidget {
  const PairingScreen({super.key});

  @override
  ConsumerState<PairingScreen> createState() => _PairingScreenState();
}

class _PairingScreenState extends ConsumerState<PairingScreen> {
  final _code = TextEditingController();

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    final code =
        await ref.read(coupleControllerProvider.notifier).createCouple();
    if (code != null && mounted) {
      // O redirect ja vai levar para a watchlist; o codigo continua
      // acessivel la pelo botao de convite no topo.
      await showDialog<void>(
        context: context,
        builder: (context) => _InviteCodeDialog(code: code),
      );
    }
  }

  Future<void> _join() async {
    if (_code.text.trim().isEmpty) return;
    final ok = await ref
        .read(coupleControllerProvider.notifier)
        .joinCouple(_code.text);
    if (!ok && mounted) {
      final error = ref.read(coupleControllerProvider).error;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.toString().replaceFirst('Bad state: ', ''))),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isLoading = ref.watch(coupleControllerProvider).isLoading;
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Quase lá'),
        actions: [
          IconButton(
            tooltip: 'Sair',
            onPressed: () => ref.read(authRepositoryProvider).signOut(),
            icon: const Icon(Icons.logout_rounded),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'A lista é de vocês dois.\nConectem as contas para começar.',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                  ),
                  const SizedBox(height: 28),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Criar nosso espaço',
                              style:
                                  Theme.of(context).textTheme.titleMedium),
                          const SizedBox(height: 6),
                          Text(
                            'Você recebe um código de 6 letras para mandar para seu par.',
                            style: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(color: scheme.onSurfaceVariant),
                          ),
                          const SizedBox(height: 16),
                          FilledButton.icon(
                            onPressed: isLoading ? null : _create,
                            icon: const Icon(Icons.favorite_rounded),
                            label: const Text('Gerar código do casal'),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Recebi um código',
                              style:
                                  Theme.of(context).textTheme.titleMedium),
                          const SizedBox(height: 16),
                          TextField(
                            controller: _code,
                            textCapitalization:
                                TextCapitalization.characters,
                            inputFormatters: [
                              LengthLimitingTextInputFormatter(6),
                            ],
                            decoration: const InputDecoration(
                              hintText: 'Ex.: K7M2QX',
                            ),
                            onSubmitted: (_) => _join(),
                          ),
                          const SizedBox(height: 12),
                          OutlinedButton(
                            onPressed: isLoading ? null : _join,
                            child: const Text('Entrar no casal'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _InviteCodeDialog extends StatelessWidget {
  const _InviteCodeDialog({required this.code});
  final String code;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Mande esse código para seu par'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SelectableText(
            code,
            style: Theme.of(context).textTheme.displaySmall?.copyWith(
                  fontWeight: FontWeight.w800,
                  letterSpacing: 6,
                ),
          ),
          const SizedBox(height: 8),
          Text(
            'Ele fica disponível depois no botão de convite da lista.',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: code));
            if (context.mounted) Navigator.of(context).pop();
          },
          child: const Text('Copiar e fechar'),
        ),
      ],
    );
  }
}
