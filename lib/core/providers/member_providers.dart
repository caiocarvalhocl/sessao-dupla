import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'firebase_providers.dart';

/// Perfil de um membro visto PELO PARCEIRO.
///
/// A regra do Firestore e `allow read, write: if request.auth.uid == uid` em
/// users/{uid}, entao ninguem le o documento do outro. couples/{id}.memberNames
/// ja e o canal por onde um lado enxerga o nome do outro; memberPhotos segue
/// exatamente a mesma forma para a foto.
class MemberProfile {
  const MemberProfile({required this.uid, this.name, this.photoUrl});

  final String uid;
  final String? name;
  final String? photoUrl;

  /// Fallback do avatar quando nao ha foto.
  String get initials {
    final source = (name ?? '').trim();
    if (source.isEmpty) return '?';
    final parts =
        source.split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return (parts.first[0] + parts.last[0]).toUpperCase();
  }
}

/// Uids dos membros do casal, na ordem gravada.
final memberUidsProvider = Provider<List<String>>((ref) {
  final couple = ref.watch(coupleDocProvider).value;
  final members = couple?['members'] as List?;
  return members?.whereType<String>().toList() ?? const [];
});

/// Perfil de qualquer membro, montado a partir do doc do casal.
///
/// Uma leitura so, num documento que a tela ja tem carregado por stream. A
/// alternativa (afrouxar a regra de users/{uid} e ler o doc do parceiro) exigia
/// um `get()` dentro da regra, cobrado como leitura a cada avaliacao.
final memberProfileProvider =
    Provider.family<MemberProfile, String>((ref, uid) {
  final couple = ref.watch(coupleDocProvider).value;
  final names = couple?['memberNames'] as Map?;
  final photos = couple?['memberPhotos'] as Map?;
  return MemberProfile(
    uid: uid,
    name: names?[uid] as String?,
    photoUrl: photos?[uid] as String?,
  );
});
