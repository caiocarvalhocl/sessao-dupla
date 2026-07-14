import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/auth/presentation/login_screen.dart';
import '../../features/auth/presentation/pairing_screen.dart';
import '../../features/profile/presentation/profile_screen.dart';
import '../../features/watchlist/presentation/details_screen.dart';
import '../../features/watchlist/presentation/search_screen.dart';
import '../../features/watchlist/presentation/watchlist_screen.dart';
import '../providers/firebase_providers.dart';
import '../widgets/shell_scaffold.dart';

final _rootNavigatorKey = GlobalKey<NavigatorState>();

/// Router com redirect em 3 estados: deslogado -> /login,
/// logado sem casal -> /pairing, logado com casal -> abas do app.
///
/// O truque do refreshListenable: o GoRouter e criado UMA vez (nao
/// recriamos o router a cada mudanca, o que perderia a pilha de navegacao).
/// Um ValueNotifier e "cutucado" quando auth ou o doc do usuario mudam,
/// e isso faz o GoRouter reavaliar o redirect.
final appRouterProvider = Provider<GoRouter>((ref) {
  final refresh = ValueNotifier(0);
  ref.onDispose(refresh.dispose);
  ref.listen(authStateProvider, (previous, next) => refresh.value++);
  ref.listen(currentUserDocProvider, (previous, next) => refresh.value++);

  return GoRouter(
    navigatorKey: _rootNavigatorKey,
    initialLocation: '/watchlist',
    refreshListenable: refresh,
    redirect: (context, state) {
      final auth = ref.read(authStateProvider);
      if (auth.isLoading) return null; // Firebase ainda restaurando sessao.

      final loggedIn = auth.value != null;
      final atLogin = state.matchedLocation == '/login';
      if (!loggedIn) return atLogin ? null : '/login';

      final userDoc = ref.read(currentUserDocProvider);
      if (userDoc.isLoading) return null;

      final hasCouple = userDoc.value?['coupleId'] != null;
      final atPairing = state.matchedLocation == '/pairing';
      if (!hasCouple) return atPairing ? null : '/pairing';

      if (atLogin || atPairing) return '/watchlist';
      return null;
    },
    routes: [
      GoRoute(
        path: '/login',
        builder: (context, state) => const LoginScreen(),
      ),
      GoRoute(
        path: '/pairing',
        builder: (context, state) => const PairingScreen(),
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => ShellScaffold(shell: shell),
        branches: [
          StatefulShellBranch(routes: [
            GoRoute(
              path: '/watchlist',
              builder: (context, state) => const WatchlistScreen(),
            ),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(
              path: '/search',
              builder: (context, state) => const SearchScreen(),
            ),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(
              path: '/profile',
              builder: (context, state) => const ProfileScreen(),
            ),
          ]),
        ],
      ),
      // Detalhe abre por cima das abas (root navigator), cobrindo a barra.
      GoRoute(
        path: '/details/:type/:id',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => DetailsScreen(
          mediaType: state.pathParameters['type']!,
          tmdbId: int.parse(state.pathParameters['id']!),
        ),
      ),
    ],
  );
});
