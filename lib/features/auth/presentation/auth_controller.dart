import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../../../core/providers/firebase_providers.dart';
import '../../notifications/data/push_repository.dart';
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
    } on GoogleSignInException catch (error, stack) {
      // O usuario fechar o seletor de contas nao e erro, e desistencia.
      // Atencao: SHA-1 nao cadastrada tambem chega aqui como "canceled",
      // porque o Credential Manager do Android nao distingue os dois casos.
      // Por isso o log, mesmo sem mostrar nada na tela.
      if (error.code == GoogleSignInExceptionCode.canceled) {
        debugPrint('Google Sign-In canceled: ${error.description}');
        state = const AsyncData(null);
        return false;
      }
      state = AsyncError(_readableGoogle(error), stack);
      return false;
    } on FirebaseAuthException catch (error, stack) {
      if (error.code.contains('cancel')) {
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

  /// Sair da conta passa por aqui, e nao direto pelo repositorio, porque
  /// duas coisas precisam acontecer em ordem: primeiro apagar o registro
  /// deste aparelho (que exige o uid, ainda disponivel), depois encerrar a
  /// sessao. Invertido, o delete bateria na regra do Firestore e falharia
  /// em silencio, e o celular continuaria recebendo push do casal.
  Future<void> signOut() async {
    final uid = ref.read(authStateProvider).value?.uid;
    if (uid != null) {
      await ref.read(pushRepositoryProvider).removeCurrentDevice(uid);
    }
    await ref.read(authRepositoryProvider).signOut();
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
        'user-not-found' ||
        'invalid-login-credentials' =>
          'Email ou senha incorretos.',
        'email-already-in-use' => 'Esse email já tem conta. Tente entrar.',
        'weak-password' => 'Senha fraca: use pelo menos 6 caracteres.',
        'invalid-email' => 'Esse email não parece válido.',
        'missing-password' => 'Digite a senha.',
        'user-disabled' =>
          'Essa conta foi desativada. Fale com o suporte do app.',
        // Acontece quando o provedor (email/senha ou Google) esta desligado
        // no console do Firebase Auth. Erro de configuracao, nao do usuario,
        // mas sem esta linha ele aparecia como codigo cru na tela.
        'operation-not-allowed' =>
          'Esse jeito de entrar está desativado no momento.',
        'requires-recent-login' =>
          'Por segurança, entre de novo antes de fazer essa alteração.',
        'network-request-failed' =>
          'Sem conexão com a internet. Verifique a rede e tente de novo.',
        'too-many-requests' =>
          'Muitas tentativas seguidas. Espere um pouco e tente de novo.',
        'account-exists-with-different-credential' =>
          'Esse email já tem conta criada com senha. Entre com email e senha.',
        'missing-google-id-token' =>
          'Login com Google não configurado neste build. '
              'Cadastre a SHA-1 do app no Firebase.',
        _ => 'Não deu certo (${error.code}). Tente de novo.',
      };

  /// Erros do lado do Google (Credential Manager), antes de chegar no
  /// Firebase. O caso mais comum em build novo é SHA-1 não cadastrada.
  String _readableGoogle(GoogleSignInException error) =>
      switch (error.code) {
        GoogleSignInExceptionCode.canceled ||
        GoogleSignInExceptionCode.interrupted =>
          'Login com Google interrompido.',
        GoogleSignInExceptionCode.clientConfigurationError =>
          'Login com Google mal configurado: a impressão digital SHA-1 '
              'deste app não está cadastrada no projeto do Firebase.',
        GoogleSignInExceptionCode.providerConfigurationError =>
          'O provedor Google não está habilitado no Firebase Auth.',
        _ => 'Não deu certo no Google (${error.code.name}). Tente de novo.',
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
            name: ref.read(currentUserNameProvider) ?? 'Alguém',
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
            name: ref.read(currentUserNameProvider) ?? 'Alguém',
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
