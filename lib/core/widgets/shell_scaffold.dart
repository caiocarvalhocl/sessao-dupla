import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/auth/data/couple_repository.dart';
import '../../features/notifications/data/push_repository.dart';
import '../../features/profile/data/avatar_repository.dart';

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
    // Conserta o proprio nome no memberNames do casal se ele tiver sido
    // gravado errado no pareamento.
    ref.watch(memberNameSyncProvider);
    // Gemeo do de cima, para a foto. Sem observar aqui, a entrada em
    // couples/{id}.memberPhotos nunca se auto-cura e a foto do parceiro
    // fica com a inicial cinza para sempre, mesmo depois de ele trocar a
    // dele. A auto-cura precisa acontecer no shell porque e a unica coisa
    // que sempre esta montada depois do login.
    ref.watch(memberPhotoSyncProvider);
    ref.listen(foregroundPushProvider, (previous, next) {
      final body = next.value?.notification?.body;
      if (body != null) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(body)));
      }
    });

    return PopScope(
      // Voltar fora da primeira aba leva para a lista em vez de fechar o
      // app, que e o comportamento esperado no Android.
      canPop: shell.currentIndex == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        FocusManager.instance.primaryFocus?.unfocus();
        shell.goBranch(0);
      },
      child: Scaffold(
        // Sem o limite de largura, lista/busca/perfil esticam borda a borda
        // em janela larga de desktop (web), e cards com poster de um lado e
        // menu do outro ficam com um vao enorme no meio. 640 e o suficiente
        // para nao apertar o telefone e nao esticar demais no desktop.
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: shell,
          ),
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: shell.currentIndex,
          onDestinationSelected: (index) {
            // O IndexedStack nao desmonta a aba que sai de cena. Sem tirar o
            // foco aqui, o campo de busca continua com o teclado preso
            // aberto por cima das outras abas.
            FocusManager.instance.primaryFocus?.unfocus();
            shell.goBranch(
              index,
              // Tocar na aba ja ativa volta para a raiz dela.
              initialLocation: index == shell.currentIndex,
            );
          },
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
      ),
    );
  }
}
