import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

/// Casca com a barra de navegacao inferior. O StatefulNavigationShell
/// preserva o estado de cada aba (scroll, texto digitado na busca)
/// ao alternar entre elas.
class ShellScaffold extends StatelessWidget {
  const ShellScaffold({super.key, required this.shell});

  final StatefulNavigationShell shell;

  @override
  Widget build(BuildContext context) {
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
