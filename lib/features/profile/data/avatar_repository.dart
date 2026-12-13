import 'dart:convert';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image/image.dart' as image;
import 'package:image_picker/image_picker.dart';

import '../../../core/providers/firebase_providers.dart';

final _decodedAvatars = <String, Uint8List>{};

Uint8List? avatarBytes(String? url) {
  const prefix = 'data:image/jpeg;base64,';
  if (url == null || !url.startsWith(prefix)) return null;

  try {
    return _decodedAvatars[url] ??= base64Decode(url.substring(prefix.length));
  } on FormatException {
    return null;
  }
}

class AvatarRepository {
  AvatarRepository(this._firestore, [ImagePicker? picker])
      : _picker = picker ?? ImagePicker();

  final FirebaseFirestore _firestore;
  final ImagePicker _picker;

  Future<XFile?> pick(ImageSource source) => _picker.pickImage(
    source: source,
    maxWidth: 384,
    maxHeight: 384,
    imageQuality: 75,
  );

  Future<void> upload({
    required String uid,
    required String coupleId,
    required XFile file,
  }) async {
    var bytes = await file.readAsBytes();
    if (bytes.length < 2 || bytes[0] != 0xff || bytes[1] != 0xd8) {
      final decoded = image.decodeImage(bytes);
      if (decoded == null) {
        throw const FormatException('Formato de foto inválido.');
      }
      final resized = decoded.width > 384 || decoded.height > 384
          ? image.copyResize(
              decoded,
              width: decoded.width >= decoded.height ? 384 : null,
              height: decoded.width < decoded.height ? 384 : null,
            )
          : decoded;
      bytes = image.encodeJpg(resized, quality: 75);
    }

    final url = 'data:image/jpeg;base64,${base64Encode(bytes)}';
    if (url.length > 200000) {
      throw const FormatException('Foto muito grande. Escolha uma foto menor.');
    }
    await _save(uid, coupleId, url);
  }

  Future<void> remove({
    required String uid,
    required String coupleId,
  }) => _save(uid, coupleId, FieldValue.delete());

  Future<void> _save(String uid, String coupleId, Object photo) async {
    final batch = _firestore.batch();
    batch.set(
      _firestore.collection('users').doc(uid),
      {
        'photoUrl': photo,
        'photoPath': FieldValue.delete(),
        'photoUpdatedAt': FieldValue.serverTimestamp(),
      },
      SetOptions(merge: true),
    );
    batch.update(
      _firestore.collection('couples').doc(coupleId),
      {'memberPhotos.$uid': photo},
    );
    await batch.commit();
  }
}

final avatarRepositoryProvider = Provider<AvatarRepository>(
  (ref) => AvatarRepository(ref.watch(firestoreProvider)),
);

/// Gemeo do memberNameSyncProvider, para a foto.
///
/// Cobre o caso de a foto ter sido trocada antes do pareamento existir, ou de a
/// copia no casal estar desatualizada. Para quando os dois valores batem, entao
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
      {'memberPhotos.$uid': photoUrl ?? FieldValue.delete()},
    );
  } catch (error) {
    debugPrint('Nao consegui sincronizar memberPhotos: $error');
  }
});
