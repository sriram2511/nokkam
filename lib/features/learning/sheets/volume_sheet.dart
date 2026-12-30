import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../domain/models/book.dart';
import '../../shared/sheet_utils.dart';
import '../widgets/learning_common.dart';

/// Full catalogue details for one search result. Returns true when the user
/// chooses to add it to the library.
Future<bool?> showVolumeSheet(
  BuildContext context, {
  required BookVolume volume,
  required bool inLibrary,
}) {
  return showFormSheet<bool>(
    context,
    builder: (_) => VolumeSheet(volume: volume, inLibrary: inLibrary),
  );
}

class VolumeSheet extends StatelessWidget {
  const VolumeSheet({super.key, required this.volume, required this.inLibrary});

  final BookVolume volume;
  final bool inLibrary;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final v = volume;
    final rows = <(String, String)>[
      if (v.publisher != null) ('Publisher', v.publisher!),
      if (v.publishedDate != null) ('Published', v.publishedDate!),
      if (v.pageCount != null) ('Pages', '${v.pageCount}'),
      if (v.language != null) ('Language', v.language!.toUpperCase()),
      if (v.categories.isNotEmpty) ('Categories', v.categories.join(', ')),
      if (v.isbn13 != null) ('ISBN-13', v.isbn13!),
      if (v.isbn10 != null) ('ISBN-10', v.isbn10!),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            BookCover(url: v.coverUrl, width: 72),
            const SizedBox(width: AppSpacing.lg),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(v.title, style: text.titleMedium),
                  if (v.subtitle != null) ...[
                    const SizedBox(height: 2),
                    Text(v.subtitle!, style: text.bodyMedium),
                  ],
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    v.authorsText ?? 'Unknown author',
                    style: text.bodySmall,
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        if (rows.isEmpty)
          Text(
            'No more details are available for this book.',
            style: text.bodySmall,
          )
        else
          for (final r in rows) DetailRow(r.$1, r.$2),
        if (v.description != null) ...[
          const SizedBox(height: AppSpacing.md),
          Text(v.description!, style: text.bodyMedium),
        ],
        if (v.previewLink != null) ...[
          const SizedBox(height: AppSpacing.md),
          Text('Preview link', style: text.labelMedium),
          const SizedBox(height: 2),
          SelectableText(v.previewLink!, style: text.bodySmall),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              icon: const Icon(Icons.copy_outlined, size: 18),
              label: const Text('Copy link'),
              onPressed: () async {
                final messenger = ScaffoldMessenger.of(context);
                await Clipboard.setData(ClipboardData(text: v.previewLink!));
                messenger.showSnackBar(
                  const SnackBar(content: Text('Link copied')),
                );
              },
            ),
          ),
        ],
        const SizedBox(height: AppSpacing.lg),
        FilledButton(
          onPressed: inLibrary ? null : () => Navigator.of(context).pop(true),
          child: Text(inLibrary ? 'In your library' : 'Add to library'),
        ),
      ],
    );
  }
}
