import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/notifications/data/push_repository.dart';

/// Casca com a barra de navegacao inferior. O StatefulNavigationShell
/// preserva o estado de cada aba (scroll, texto digitado na busca)
/// ao alternar entre elas. Tambem e o ponto de bootstrap do push, por
/// ser o primeiro widget estavel depois do login.
class ShellScaffold extends ConsumerWidget {
  const ShellScaffold({super.key, required this.shell});

  final StatefulNavigationShell shell;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(pushSetupProvider);
    ref.listen(foregroundPushProvider, (previous, next) {
      final body = next.value?.notification?.body;
      if (body != null) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(body)));
      }
    });

    return Scaffold(
      body: shell,
      bottomNavigationBar: NavigationBar(
        selectedIndex: shell.currentIndex,
        onDestinationSelected: (index) => shell.goBranch(
          index,
          // Tocar na aba ja ativa volta para a raiz dela.
          initialLocation: index == shell.currentIndex,
        ),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.theaters_outlined),
            selectedIcon: Icon(Icons.theaters_rounded),
            label: 'Lista',
          ),
          NavigationDestination(
            icon: Icon(Icons.search_rounded),
            label: 'Buscar',
          ),
          NavigationDestination(
            icon: Icon(Icons.favorite_outline_rounded),
            selectedIcon: Icon(Icons.favorite_rounded),
            label: 'Perfil',
          ),
        ],
      ),
    );
  }
}
