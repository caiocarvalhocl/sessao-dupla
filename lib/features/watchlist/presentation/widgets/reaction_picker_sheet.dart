import 'package:flutter/material.dart';

import '../../domain/item_reaction.dart';

class ReactionPick {
  const ReactionPick.value(this.value) : clear = false;
  const ReactionPick.clear()
      : value = ReactionValue.meh,
        clear = true;

  final ReactionValue value;
  final bool clear;
}

Future<ReactionPick?> showReactionPicker({
  required BuildContext context,
  ReactionValue? current,
  bool isVerdict = false,
}) {
  return showModalBottomSheet<ReactionPick>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) {
      final theme = Theme.of(sheetContext);
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                isVerdict ? 'E aí, valeu a pena?' : 'O que você achou disso?',
                style: theme.textTheme.titleMedium,
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final value in ReactionValue.values)
                    ChoiceChip(
                      selected: value == current,
                      avatar: Text(
                        value.emoji,
                        style: const TextStyle(fontSize: 18),
                      ),
                      label: Text(value.label),
                      onSelected: (_) => Navigator.of(sheetContext)
                          .pop(ReactionPick.value(value)),
                    ),
                ],
              ),
              if (current != null) ...[
                const SizedBox(height: 4),
                TextButton.icon(
                  icon: const Icon(Icons.close),
                  label: const Text('Remover minha reação'),
                  onPressed: () =>
                      Navigator.of(sheetContext).pop(const ReactionPick.clear()),
                ),
              ],
            ],
          ),
        ),
      );
    },
  );
}
