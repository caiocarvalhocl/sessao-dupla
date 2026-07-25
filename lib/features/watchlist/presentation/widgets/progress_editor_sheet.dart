import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../domain/watch_progress.dart';

Future<WatchProgress?> showProgressEditor({
  required BuildContext context,
  required bool isSeries,
  WatchProgress? current,
}) {
  return showModalBottomSheet<WatchProgress>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheetContext) => Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(sheetContext).viewInsets.bottom,
      ),
      child: _ProgressEditor(isSeries: isSeries, current: current),
    ),
  );
}

class _ProgressEditor extends StatefulWidget {
  const _ProgressEditor({required this.isSeries, this.current});

  final bool isSeries;
  final WatchProgress? current;

  @override
  State<_ProgressEditor> createState() => _ProgressEditorState();
}

class _ProgressEditorState extends State<_ProgressEditor> {
  late final TextEditingController _season;
  late final TextEditingController _episode;
  late final TextEditingController _minutes;

  @override
  void initState() {
    super.initState();
    _season = TextEditingController(
      text: widget.current?.season?.toString() ?? (widget.isSeries ? '1' : ''),
    );
    _episode = TextEditingController(
      text: widget.current?.episode?.toString() ?? (widget.isSeries ? '1' : ''),
    );
    _minutes = TextEditingController(
      text: widget.current?.positionMinutes?.toString() ?? '',
    );
  }

  @override
  void dispose() {
    _season.dispose();
    _episode.dispose();
    _minutes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Onde paramos', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(
              'Esse marcador é de vocês dois, não de cada um.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.outline,
                  ),
            ),
            const SizedBox(height: 16),
            if (widget.isSeries) ...[
              Row(
                children: [
                  Expanded(child: _field(_season, 'Temporada')),
                  const SizedBox(width: 12),
                  Expanded(child: _field(_episode, 'Episódio')),
                ],
              ),
              const SizedBox(height: 12),
            ],
            _field(
              _minutes,
              widget.isSeries ? 'Minuto do episódio' : 'Minuto do filme',
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: _submit,
                child: const Text('Salvar marcador'),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Para marcar como assistido, use o menu de status do card.',
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: Theme.of(context).colorScheme.outline,
                  ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _field(TextEditingController controller, String label) => TextField(
        controller: controller,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        decoration: InputDecoration(
          labelText: label,
          border: const OutlineInputBorder(),
        ),
      );

  void _submit() {
    Navigator.of(context).pop(
      WatchProgress(
        season: widget.isSeries ? int.tryParse(_season.text) : null,
        episode: widget.isSeries ? int.tryParse(_episode.text) : null,
        positionMinutes: int.tryParse(_minutes.text) ?? 0,
      ),
    );
  }
}
