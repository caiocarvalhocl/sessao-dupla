import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/firebase_providers.dart';
import '../data/auth_repository.dart';
import '../data/couple_repository.dart';

/// Controller de login/cadastro. Riverpod manual (Notifier), sem codegen.
class AuthController extends Notifier<AsyncValue<void>> {
  @override
  AsyncValue<void> build() => const AsyncData(null);

  Future<bool> signIn(String email, String password) => _run(
        () => ref
            .read(authRepositoryProvider)
            .signIn(email: email, password: password),
      );

  Future<bool> signUp(String name, String email, String password) => _run(
        () => ref
            .read(authRepositoryProvider)
            .signUp(name: name, email: email, password: password),
      );

  Future<bool> signInWithGoogle() async {
    state = const AsyncLoading();
    try {
      await ref.read(authRepositoryProvider).signInWithGoogle();
      state = const AsyncData(null);
      return true;
    } on FirebaseAuthException catch (error, stack) {
      if (error.code.contains('cancel')) {
        // Usuario fechou o fluxo do Google: nao e erro, so desistencia.
        state = const AsyncData(null);
        return false;
      }
      state = AsyncError(_readable(error), stack);
      return false;
    } catch (error, stack) {
      state = AsyncError(error, stack);
      return false;
    }
  }

  Future<bool> resetPassword(String email) => _run(
        () => ref.read(authRepositoryProvider).sendPasswordReset(email),
      );

  Future<bool> _run(Future<void> Function() action) async {
    state = const AsyncLoading();
    try {
      await action();
      state = const AsyncData(null);
      return true;
    } on FirebaseAuthException catch (error, stack) {
      state = AsyncError(_readable(error), stack);
      return false;
    } catch (error, stack) {
      state = AsyncError(error, stack);
      return false;
    }
  }

  String _readable(FirebaseAuthException error) => switch (error.code) {
        'invalid-credential' ||
        'wrong-password' ||
        'user-not-found' =>
          'Email ou senha incorretos.',
        'email-already-in-use' => 'Esse email já tem conta. Tente entrar.',
        'weak-password' => 'Senha fraca: use pelo menos 6 caracteres.',
        'invalid-email' => 'Esse email não parece válido.',
        'too-many-requests' =>
          'Muitas tentativas seguidas. Espere um pouco e tente de novo.',
        _ => 'Não deu certo (${error.code}). Tente de novo.',
      };
}

final authControllerProvider =
    NotifierProvider<AuthController, AsyncValue<void>>(AuthController.new);

/// Controller do pareamento por codigo.
class CoupleController extends Notifier<AsyncValue<void>> {
  @override
  AsyncValue<void> build() => const AsyncData(null);

  Future<String?> createCouple() async {
    state = const AsyncLoading();
    try {
      final user = ref.read(authStateProvider).value!;
      final code = await ref.read(coupleRepositoryProvider).createCouple(
            uid: user.uid,
            name: user.displayName ?? 'Alguém',
          );
      state = const AsyncData(null);
      return code;
    } catch (error, stack) {
      state = AsyncError(error, stack);
      return null;
    }
  }

  Future<bool> joinCouple(String code) async {
    state = const AsyncLoading();
    try {
      final user = ref.read(authStateProvider).value!;
      await ref.read(coupleRepositoryProvider).joinCouple(
            uid: user.uid,
            name: user.displayName ?? 'Alguém',
            code: code,
          );
      state = const AsyncData(null);
      return true;
    } catch (error, stack) {
      state = AsyncError(error, stack);
      return false;
    }
  }
}

final coupleControllerProvider =
    NotifierProvider<CoupleController, AsyncValue<void>>(CoupleController.new);
