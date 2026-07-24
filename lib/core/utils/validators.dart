/// Validadores de formulario compartilhados.
///
/// Ficam fora da tela de propósito: as mesmas regras valem para login,
/// cadastro e recuperacao de senha, e regra duplicada em tres lugares
/// diverge na primeira alteracao.
class Validators {
  Validators._();

  /// Nao existe regex que aceite exatamente os emails validos do RFC 5322
  /// e recuse todos os invalidos, e tentar chegar perto produz um monstro
  /// impossivel de manter. Esta versao pega os erros que o usuario comete
  /// de verdade (sem arroba, sem dominio, sem ponto, com espaco no meio) e
  /// deixa a validacao definitiva para o Firebase, que e quem tem a
  /// palavra final de qualquer jeito.
  static final _emailPattern = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]{2,}$');

  static String? email(String? value) {
    final email = value?.trim() ?? '';
    if (email.isEmpty) return 'Digite seu email';
    if (!_emailPattern.hasMatch(email)) return 'Esse email não parece válido';
    return null;
  }

  /// Seis caracteres e o minimo que o Firebase aceita; validar aqui evita
  /// uma ida ao servidor so para receber `weak-password` de volta.
  static String? password(String? value) {
    final password = value ?? '';
    if (password.isEmpty) return 'Digite uma senha';
    if (password.length < 6) return 'Pelo menos 6 caracteres';
    return null;
  }

  /// So no cadastro. Sem este campo, um erro de digitacao na senha vira
  /// uma conta que o usuario nao consegue mais acessar, e o unico caminho
  /// de volta e a recuperacao por email.
  static String? passwordConfirmation(String? value, String password) {
    if (value == null || value.isEmpty) return 'Repita a senha';
    if (value != password) return 'As senhas não são iguais';
    return null;
  }

  static String? name(String? value) {
    final name = value?.trim() ?? '';
    if (name.isEmpty) return 'Como podemos te chamar?';
    if (name.length < 2) return 'Nome muito curto';
    if (name.length > 40) return 'Nome muito longo (máximo 40 caracteres)';
    return null;
  }
}
