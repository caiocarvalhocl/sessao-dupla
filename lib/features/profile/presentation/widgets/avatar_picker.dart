import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../../../core/providers/firebase_providers.dart';
import '../../data/avatar_repository.dart';
import 'member_avatar.dart';

/// Bloco de troca de foto para a ProfileScreen.
///
/// Uso: const AvatarPicker() no lugar do CircleAvatar de iniciais.
///
/// O raio default casa com o radius 28 que a ProfileScreen ja usava, para a
/// troca nao mexer no layout da linha.
class AvatarPicker extends ConsumerStatefulWidget {
  const AvatarPicker({super.key, this.radius = 28});

  final double radius;

  @override
  ConsumerState<AvatarPicker> createState() => _AvatarPickerState();
}

class _AvatarPickerState extends ConsumerState<AvatarPicker> {
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final uid = ref.watch(authStateProvider).value?.uid;
    if (uid == null) return const SizedBox.shrink();

    return Stack(
      alignment: Alignment.bottomRight,
      children: [
        // Tocar na foto abre ela em tela cheia; trocar continua sendo o
        // botao de camera no canto. Sem essa separacao, ver a propria foto
        // exigiria abrir o seletor, que e a acao destrutiva das duas.
        MemberAvatar(
          uid: uid,
          radius: widget.radius,
          viewable: true,
          onEdit: _openSheet,
        ),
        if (_busy)
          const Positioned.fill(
            child: Center(
              child: SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          )
        else
          Material(
            color: Theme.of(context).colorScheme.primary,
            shape: const CircleBorder(),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: _openSheet,
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: Icon(
                  Icons.photo_camera,
                  size: 16,
                  color: Theme.of(context).colorScheme.onPrimary,
                ),
              ),
            ),
          ),
      ],
    );
  }

  Future<void> _openSheet() async {
    final userDoc = ref.read(currentUserDocProvider).value;
    final hasPhoto = (userDoc?['photoUrl'] as String?)?.isNotEmpty ?? false;

    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Escolher da galeria'),
              onTap: () => Navigator.of(sheetContext).pop('gallery'),
            ),
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('Tirar uma foto'),
              onTap: () => Navigator.of(sheetContext).pop('camera'),
            ),
            if (hasPhoto)
              ListTile(
                leading: const Icon(Icons.delete_outline),
                title: const Text('Remover foto'),
                onTap: () => Navigator.of(sheetContext).pop('remove'),
              ),
          ],
        ),
      ),
    );
    if (action == null) return;
    await _run(action);
  }

  Future<void> _run(String action) async {
    final uid = ref.read(authStateProvider).value?.uid;
    final coupleId = ref.read(coupleIdProvider);
    if (uid == null || coupleId == null) return;

    final repository = ref.read(avatarRepositoryProvider);
    final previousPath =
        ref.read(currentUserDocProvider).value?['photoPath'] as String?;

    try {
      if (action == 'remove') {
        setState(() => _busy = true);
        await repository.remove(
          uid: uid,
          coupleId: coupleId,
          previousPath: previousPath,
        );
      } else {
        final file = await repository.pick(
          action == 'camera' ? ImageSource.camera : ImageSource.gallery,
        );
        if (file == null) return; // usuario cancelou
        setState(() => _busy = true);
        await repository.upload(
          uid: uid,
          coupleId: coupleId,
          file: file,
          previousPath: previousPath,
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Não consegui atualizar a foto: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}
