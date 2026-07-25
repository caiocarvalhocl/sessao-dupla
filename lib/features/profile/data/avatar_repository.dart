import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/providers/firebase_providers.dart';

/// Upload e troca da foto de perfil.
///
/// Tres decisoes que evitam retrabalho:
///
/// 1. Cada upload gera um nome de arquivo NOVO (timestamp). Resolve cache
///    busting de graca: o cached_network_image nunca ve a mesma URL apontando
///    para conteudo diferente. Com nome fixo, o usuario troca a foto e jura que
///    o app quebrou.
/// 2. O arquivo anterior e apagado usando o photoPath guardado em users/{uid}.
///    Sem isso o bucket vira deposito.
/// 3. Escrita DUPLA: users/{uid} e canonico e privado (guarda photoPath, que e
///    dado interno), couples/{id}.memberPhotos e a copia que o parceiro le.
///    Mesmo desenho do memberNames que voce ja usa.
class AvatarRepository {
  AvatarRepository(this._firestore, this._storage, [ImagePicker? picker])
      : _picker = picker ?? ImagePicker();

  final FirebaseFirestore _firestore;
  final FirebaseStorage _storage;
  final ImagePicker _picker;

  /// Abre camera ou galeria e ja devolve a imagem reduzida.
  ///
  /// maxWidth/maxHeight/imageQuality do proprio image_picker dao conta do
  /// recado para avatar. Nao vale puxar flutter_image_compress so por isso: e
  /// mais uma dependencia nativa para quebrar no build do iOS, e voce nao tem
  /// Mac para depurar.
  Future<File?> pick(ImageSource source) async {
    final picked = await _picker.pickImage(
      source: source,
      maxWidth: 512,
      maxHeight: 512,
      imageQuality: 80,
    );
    return picked == null ? null : File(picked.path);
  }

  Future<String> upload({
    required String uid,
    required String coupleId,
    required File file,
    String? previousPath,
  }) async {
    final path = 'avatars/$uid/${DateTime.now().millisecondsSinceEpoch}.jpg';
    final ref = _storage.ref(path);

    await ref.putFile(
      file,
      SettableMetadata(
        contentType: 'image/jpeg',
        // A URL ja e unica por upload, entao cache longo no CDN e seguro.
        cacheControl: 'public, max-age=604800',
      ),
    );
    final url = await ref.getDownloadURL();

    final batch = _firestore.batch();
    batch.set(
      _firestore.collection('users').doc(uid),
      {
        'photoUrl': url,
        'photoPath': path,
        'photoUpdatedAt': FieldValue.serverTimestamp(),
      },
      SetOptions(merge: true),
    );
    // Caminho com ponto: gravar memberPhotos inteiro apagaria a entrada do
    // parceiro, mesmo erro que o mapa de reacoes evita.
    batch.update(
      _firestore.collection('couples').doc(coupleId),
      {'memberPhotos.$uid': url},
    );
    await batch.commit();

    // Limpeza best-effort: falhar aqui nao pode derrubar a troca de foto.
    if (previousPath != null && previousPath.isNotEmpty) {
      try {
        await _storage.ref(previousPath).delete();
      } on FirebaseException catch (error) {
        debugPrint('Nao consegui apagar o avatar anterior: ${error.code}');
      }
    }
    return url;
  }

  Future<void> remove({
    required String uid,
    required String coupleId,
    String? previousPath,
  }) async {
    final batch = _firestore.batch();
    batch.set(
      _firestore.collection('users').doc(uid),
      {
        'photoUrl': FieldValue.delete(),
        'photoPath': FieldValue.delete(),
        'photoUpdatedAt': FieldValue.serverTimestamp(),
      },
      SetOptions(merge: true),
    );
    batch.update(
      _firestore.collection('couples').doc(coupleId),
      {'memberPhotos.$uid': FieldValue.delete()},
    );
    await batch.commit();

    if (previousPath != null && previousPath.isNotEmpty) {
      try {
        await _storage.ref(previousPath).delete();
      } on FirebaseException catch (_) {}
    }
  }
}

final firebaseStorageProvider = Provider<FirebaseStorage>(
  (ref) => FirebaseStorage.instance,
);

final avatarRepositoryProvider = Provider<AvatarRepository>(
  (ref) => AvatarRepository(
    ref.watch(firestoreProvider),
    ref.watch(firebaseStorageProvider),
  ),
);

/// Gemeo do memberNameSyncProvider, para a foto.
///
/// Cobre o caso de a foto ter sido trocada antes do pareamento existir, ou de o
/// batch ter falhado pela metade. Para assim que os dois valores batem, entao
/// nao gera escrita em loop.
final memberPhotoSyncProvider = FutureProvider<void>((ref) async {
  final uid = ref.watch(authStateProvider).value?.uid;
  final coupleId = ref.watch(coupleIdProvider);
  final photoUrl = ref.watch(currentUserDocProvider).value?['photoUrl'] as String?;
  final couple = ref.watch(coupleDocProvider).value;
  if (uid == null || coupleId == null || couple == null) return;

  final stored = (couple['memberPhotos'] as Map?)?[uid] as String?;
  if (stored == photoUrl) return;

  try {
    await ref.read(firestoreProvider).collection('couples').doc(coupleId).update(
      {
        'memberPhotos.$uid':
            photoUrl == null ? FieldValue.delete() : photoUrl,
      },
    );
  } catch (error) {
    debugPrint('Nao consegui sincronizar memberPhotos: $error');
  }
});
