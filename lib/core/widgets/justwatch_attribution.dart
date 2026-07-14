import 'package:flutter/material.dart';

import '../config/app_config.dart';

/// Selo de atribuicao da JustWatch. Obrigatorio em toda tela que exibir
/// disponibilidade de streaming (condicao da parceria TMDB + JustWatch).
class JustWatchAttribution extends StatelessWidget {
  const JustWatchAttribution({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.live_tv_rounded, size: 14, color: scheme.onSurfaceVariant),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            AppConfig.justWatchAttribution,
            style: Theme.of(context)
                .textTheme
                .bodySmall
                ?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ),
      ],
    );
  }
}
