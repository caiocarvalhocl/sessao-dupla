import 'package:flutter/material.dart';

import '../../domain/item_comment.dart';

/// Resultado do editor. `text` nulo significa apagar o comentario.
class CommentEdit {
  const CommentEdit(this.text);
  const CommentEdit.delete() : text = null;

  final String? text;
}

/// Abre o editor de comentario. Devolve nulo se a pessoa fechou sem salvar.
///
/// Sheet e nao dialog: o teclado ocupa metade da tela num celular, e dialog
/// com teclado aberto vira uma faixa apertada no meio. O sheet sobe junto com
/// o teclado e o campo continua visivel.
Future<CommentEdit?> showCommentEditor({
  required BuildContext context,
  required String itemTitle,
  required bool isVerdict,
  String? current,
}) {
  return showModalBottomSheet<CommentEdit>(
    context: context,
    // Sem isto o sheet nao sobe com o teclado e o campo fica escondido atras
    // dele.
    isScrollControlled: true,
    builder: (sheetContext) => _CommentEditor(
      itemTitle: itemTitle,
      isVerdict: isVerdict,
      current: current,
    ),
  );
}

class _CommentEditor extends StatefulWidget {
  const _CommentEditor({
    required this.itemTitle,
    required this.isVerdict,
    this.current,
  });

  final String itemTitle;
  final bool isVerdict;
  final String? current;

  @override
  State<_CommentEditor> createState() => _CommentEditorState();
}

class _CommentEditorState extends State<_CommentEditor> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.current ?? '');

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final text = _controller.text;
    final count = ItemComment.countOf(text);
    final withinLimit = ItemComment.isWithinLimit(text);
    final isEmpty = ItemComment.isEmpty(text);
    final hadComment = widget.current != null && widget.current!.isNotEmpty;

    return Padding(
      // viewInsets.bottom e a altura do teclado. Somado ao padding proprio,
      // mantem o botao de salvar acima dele.
      padding: EdgeInsets.fromLTRB(
        20,
        20,
        20,
        20 + MediaQuery.of(context).viewInsets.bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.isVerdict ? 'O que você achou?' : 'Por que quer ver?',
            style: theme.textTheme.titleMedium
                ?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 2),
          Text(
            widget.itemTitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _controller,
            autofocus: true,
            maxLines: 4,
            minLines: 2,
            textCapitalization: TextCapitalization.sentences,
            // Sem `maxLength` de proposito: o enforcement nativo corta por
            // unidade UTF-16 e partiria um emoji ao meio. Aqui o limite so
            // desabilita o botao, e nada e cortado.
            decoration: InputDecoration(
              hintText: widget.isVerdict
                  ? 'Escreva o que achou, com os emojis que quiser'
                  : 'Escreva o motivo, com os emojis que quiser',
              border: const OutlineInputBorder(),
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              if (hadComment)
                TextButton.icon(
                  onPressed: () =>
                      Navigator.of(context).pop(const CommentEdit.delete()),
                  icon: const Icon(Icons.delete_outline_rounded, size: 18),
                  label: const Text('Apagar'),
                ),
              const Spacer(),
              Text(
                '$count/${ItemComment.maxCharacters}',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: withinLimit
                      ? theme.colorScheme.onSurfaceVariant
                      : theme.colorScheme.error,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              // Vazio com comentario anterior significa apagar; vazio sem
              // comentario anterior nao tem o que fazer.
              onPressed: !withinLimit || (isEmpty && !hadComment)
                  ? null
                  : () => Navigator.of(context).pop(
                        isEmpty
                            ? const CommentEdit.delete()
                            : CommentEdit(_controller.text),
                      ),
              child: Text(hadComment ? 'Salvar' : 'Comentar'),
            ),
          ),
        ],
      ),
    );
  }
}
