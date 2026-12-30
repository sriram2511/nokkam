import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_palette.dart';
import '../../core/theme/app_tokens.dart';
import '../../core/utils/date_utils.dart';
import '../../data/providers.dart';
import '../../domain/models/book.dart';
import '../../domain/services/google_books_parser.dart';
import '../dashboard/widgets/dashboard_primitives.dart';
import 'providers/learning_providers.dart';
import 'sheets/api_key_sheet.dart';
import 'sheets/book_form_sheet.dart';
import 'sheets/volume_sheet.dart';
import 'widgets/learning_common.dart';

/// Search Google Books and add results to the library. Needs internet and an
/// API key. Everything else in Learning works without either.
class DiscoverPage extends ConsumerStatefulWidget {
  const DiscoverPage({super.key});

  @override
  ConsumerState<DiscoverPage> createState() => _DiscoverPageState();
}

class _DiscoverPageState extends ConsumerState<DiscoverPage> {
  final _query = TextEditingController();
  SearchField _field = SearchField.all;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  void _search() {
    FocusScope.of(context).unfocus();
    ref.read(discoverProvider.notifier).search(_query.text, _field);
  }

  Future<void> _add(BookVolume v) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final result = await ref
          .read(bookRepositoryProvider)
          .addBook(BookDraft.fromVolume(v));
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            result.wasAdded
                ? 'Added "${v.title}" to your library'
                : '"${v.title}" is already in your library',
          ),
        ),
      );
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text("Couldn't add that book. Try again.")),
      );
    }
  }

  Future<void> _details(BookVolume v, bool inLibrary) async {
    final add = await showVolumeSheet(context, volume: v, inLibrary: inLibrary);
    if (add == true) await _add(v);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final state = ref.watch(discoverProvider);
    final keys = ref.watch(libraryKeysProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Discover books'),
        shape: Border(bottom: BorderSide(color: p.border)),
        actions: [
          IconButton(
            tooltip: 'Google Books API key',
            icon: const Icon(Icons.key_outlined),
            onPressed: () => showApiKeySheet(context),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.lg,
              AppSpacing.lg,
              AppSpacing.sm,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: _query,
                  textInputAction: TextInputAction.search,
                  onSubmitted: (_) => _search(),
                  decoration: InputDecoration(
                    hintText: 'Title, author, ISBN or keywords',
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: IconButton(
                      tooltip: 'Search',
                      icon: const Icon(Icons.arrow_forward),
                      onPressed: _search,
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                Wrap(
                  spacing: AppSpacing.sm,
                  children: [
                    for (final f in SearchField.values)
                      ChoiceChip(
                        label: Text(f.label),
                        selected: f == _field,
                        onSelected: (_) => setState(() => _field = f),
                      ),
                  ],
                ),
              ],
            ),
          ),
          Expanded(
            child: _Results(
              state: state,
              keys: keys,
              onDetails: _details,
              onAdd: _add,
            ),
          ),
        ],
      ),
    );
  }
}

class _Results extends ConsumerWidget {
  const _Results({
    required this.state,
    required this.keys,
    required this.onDetails,
    required this.onAdd,
  });

  final DiscoverState state;
  final LibraryKeys keys;
  final void Function(BookVolume, bool) onDetails;
  final Future<void> Function(BookVolume) onAdd;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final p = context.palette;
    final notifier = ref.read(discoverProvider.notifier);

    switch (state.phase) {
      case DiscoverPhase.idle:
        return _Message(
          icon: Icons.search,
          title: 'Find your next book',
          body:
              'Search Google Books by title, author, ISBN or keywords. '
              'Searching needs internet. Your library works without it.',
          actions: [
            TextButton(
              onPressed: () => showBookFormSheet(context),
              child: const Text('Add a book manually'),
            ),
          ],
        );
      case DiscoverPhase.loading:
        return const Center(child: CircularProgressIndicator());
      case DiscoverPhase.failed:
        return _FailureView(failure: state.failure!, onRetry: notifier.refresh);
      case DiscoverPhase.loaded:
        break;
    }

    if (state.items.isEmpty) {
      return _Message(
        icon: Icons.search_off,
        title: 'No books found',
        body: 'Try a different spelling, fewer words or another search type.',
        actions: [
          TextButton(
            onPressed: () => showBookFormSheet(context),
            child: const Text('Add a book manually'),
          ),
        ],
      );
    }

    final notice = _notice(state);
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.sm,
        AppSpacing.lg,
        AppSpacing.xxl,
      ),
      children: [
        if (notice != null)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.md),
            child: DashboardCard(
              child: Row(
                children: [
                  Icon(
                    Icons.cloud_off_outlined,
                    size: 18,
                    color: p.textSecondary,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(child: Text(notice, style: text.bodySmall)),
                  TextButton(
                    onPressed: notifier.refresh,
                    child: const Text('Refresh'),
                  ),
                ],
              ),
            ),
          ),
        for (final v in state.items)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.md),
            child: _ResultTile(
              volume: v,
              inLibrary: keys.contains(v),
              onDetails: () => onDetails(v, keys.contains(v)),
              onAdd: () => onAdd(v),
            ),
          ),
        if (state.moreFailure != null)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.sm),
            child: InlineError(
              message: _failureText(state.moreFailure!),
              onRetry: notifier.loadMore,
            ),
          ),
        if (state.hasMore)
          Center(
            child: state.loadingMore
                ? const Padding(
                    padding: EdgeInsets.all(AppSpacing.md),
                    child: SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                : OutlinedButton(
                    onPressed: notifier.loadMore,
                    child: const Text('Load more'),
                  ),
          )
        else
          Center(
            child: Text(
              'End of results · ${formatInt(state.items.length)} shown',
              style: text.labelMedium,
            ),
          ),
      ],
    );
  }

  static String? _notice(DiscoverState s) {
    final f = s.offlineFallback;
    if (f != null) {
      final why = switch (f.kind) {
        BookCatalogFailureKind.offline => "You're offline.",
        BookCatalogFailureKind.rateLimited =>
          'Google Books is limiting requests right now.',
        _ => "Couldn't reach Google Books.",
      };
      return '$why Showing results saved earlier.';
    }
    if (s.fromCache) return 'Showing results saved on this device.';
    return null;
  }
}

String _failureText(BookCatalogFailure f) => switch (f.kind) {
  BookCatalogFailureKind.offline =>
    "Couldn't connect. Check your internet connection.",
  BookCatalogFailureKind.rateLimited =>
    'Google Books is limiting requests. Try again later, or use your own '
        'API key.',
  BookCatalogFailureKind.badKey => 'Google Books did not accept the API key.',
  BookCatalogFailureKind.server =>
    'Google Books had a problem. Try again in a moment.',
  BookCatalogFailureKind.unexpected =>
    'Something unexpected came back from Google Books.',
};

class _FailureView extends StatelessWidget {
  const _FailureView({required this.failure, required this.onRetry});

  final BookCatalogFailure failure;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final needsKey =
        failure.kind == BookCatalogFailureKind.badKey ||
        failure.kind == BookCatalogFailureKind.rateLimited;
    final offline = failure.kind == BookCatalogFailureKind.offline;
    return _Message(
      icon: offline ? Icons.cloud_off_outlined : Icons.error_outline,
      title: switch (failure.kind) {
        BookCatalogFailureKind.offline => "You're offline",
        BookCatalogFailureKind.rateLimited => 'Search limit reached',
        BookCatalogFailureKind.badKey => 'API key problem',
        _ => "Couldn't search",
      },
      body: offline
          ? "${_failureText(failure)} You can still add books by hand and "
                'track your reading.'
          : _failureText(failure),
      actions: [
        if (needsKey)
          FilledButton(
            onPressed: () => showApiKeySheet(context),
            child: const Text('Set API key'),
          ),
        if (offline)
          TextButton(
            onPressed: () => showBookFormSheet(context),
            child: const Text('Add a book manually'),
          ),
        TextButton(onPressed: onRetry, child: const Text('Try again')),
      ],
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({
    required this.icon,
    required this.title,
    required this.body,
    this.actions = const [],
  });

  final IconData icon;
  final String title;
  final String body;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final p = context.palette;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 36, color: p.textSecondary),
            const SizedBox(height: AppSpacing.md),
            Text(title, style: text.titleMedium, textAlign: TextAlign.center),
            const SizedBox(height: AppSpacing.xs),
            Text(body, style: text.bodyMedium, textAlign: TextAlign.center),
            const SizedBox(height: AppSpacing.md),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: AppSpacing.sm,
              children: actions,
            ),
          ],
        ),
      ),
    );
  }
}

class _ResultTile extends StatelessWidget {
  const _ResultTile({
    required this.volume,
    required this.inLibrary,
    required this.onDetails,
    required this.onAdd,
  });

  final BookVolume volume;
  final bool inLibrary;
  final VoidCallback onDetails;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final v = volume;
    final facts = [
      if (v.publishedYear != null) v.publishedYear!,
      if (v.pageCount != null) '${v.pageCount} pages',
      if (v.publisher != null) v.publisher!,
    ].join(' · ');
    return DashboardCard(
      padding: const EdgeInsets.all(AppSpacing.md),
      onTap: onDetails,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          BookCover(url: v.coverUrl, width: 48),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  v.title,
                  style: text.titleMedium?.copyWith(fontSize: 15),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  v.authorsText ?? 'Unknown author',
                  style: text.bodySmall,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                if (facts.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    facts,
                    style: text.labelMedium,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
                const SizedBox(height: AppSpacing.xs),
                Wrap(
                  spacing: AppSpacing.sm,
                  children: [
                    TextButton(
                      onPressed: onDetails,
                      child: const Text('More info'),
                    ),
                    if (inLibrary)
                      const TextButton(
                        onPressed: null,
                        child: Text('In library'),
                      )
                    else
                      FilledButton.tonal(
                        onPressed: onAdd,
                        child: const Text('Add'),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
