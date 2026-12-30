import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/router/app_routes.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/app_tokens.dart';
import '../../data/providers.dart';
import '../../domain/models/book.dart';
import '../../domain/services/reading_stats.dart';
import '../dashboard/widgets/dashboard_primitives.dart';
import '../health/widgets/health_common.dart';
import '../shell/nokkam_drawer.dart';
import 'book_details_page.dart';
import 'discover_page.dart';
import 'library_page.dart';
import 'providers/learning_providers.dart';
import 'reading_goals_page.dart';
import 'reading_history_page.dart';
import 'sheets/goals_sheet.dart';
import 'sheets/log_reading_sheet.dart';
import 'widgets/learning_common.dart';

/// Learning dashboard. Every figure comes from the local library and
/// reading sessions. Nothing here needs internet.
class LearningPage extends ConsumerWidget {
  const LearningPage({super.key});

  void _open(BuildContext context, Widget page) {
    Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => page));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final books = ref.watch(booksProvider);
    final stats = ref.watch(readingStatsProvider);
    final sessions = ref.watch(allSessionsProvider);
    final today = ref.watch(clockProvider)();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Learning'),
        shape: Border(bottom: BorderSide(color: p.border)),
      ),
      drawer: const NokkamDrawer(current: AppRoute.learning),
      floatingActionButton: FloatingActionButton(
        tooltip: 'Log reading',
        onPressed: () => showLogReadingSheet(context),
        child: const Icon(Icons.add),
      ),
      body: LearningScroll(
        children: [
          AsyncSection<List<PersonalBook>>(
            value: books,
            onRetry: () => ref.invalidate(booksProvider),
            builder: (list) => _LibraryStats(books: list),
          ),
          AsyncSection<ReadingStats>(
            value: stats,
            onRetry: () => ref.invalidate(allSessionsProvider),
            loadingHeight: 120,
            builder: (s) => _TodayCard(
              stats: s,
              onEditGoals: () => showGoalsSheet(context, s.goals),
            ),
          ),
          AsyncSection<List<PersonalBook>>(
            value: books,
            builder: (list) => _CurrentlyReading(
              books: [
                for (final b in list)
                  if (b.status == BookStatus.reading) b,
              ],
              hasBooks: list.isNotEmpty,
              onOpen: (b) => _open(context, BookDetailsPage(bookId: b.id)),
              onAdd: () => _open(context, const LibraryPage()),
            ),
          ),
          AsyncSection<List<ReadingSession>>(
            value: sessions,
            builder: (list) => HealthCard(
              title: 'Recent activity',
              actionLabel: list.isEmpty ? null : 'See all',
              onAction: () => _open(context, const ReadingHistoryPage()),
              child: list.isEmpty
                  ? const EmptyHint(
                      message: 'No reading logged yet. Tap + to log a session.',
                    )
                  : Column(
                      children: [
                        for (final s in list.take(5))
                          SessionTile(session: s, today: today),
                      ],
                    ),
            ),
          ),
          _NavTile(
            icon: Icons.local_library_outlined,
            title: 'My library',
            subtitle: 'Your books and their status',
            onTap: () => _open(context, const LibraryPage()),
          ),
          _NavTile(
            icon: Icons.travel_explore_outlined,
            title: 'Discover books',
            subtitle: 'Search Google Books',
            onTap: () => _open(context, const DiscoverPage()),
          ),
          _NavTile(
            icon: Icons.history,
            title: 'Reading history',
            subtitle: 'Days, books, weekly and monthly totals',
            onTap: () => _open(context, const ReadingHistoryPage()),
          ),
          _NavTile(
            icon: Icons.flag_outlined,
            title: 'Reading goals',
            subtitle: 'Daily and weekly targets, streaks',
            onTap: () => _open(context, const ReadingGoalsPage()),
          ),
        ],
      ),
    );
  }
}

class _LibraryStats extends StatelessWidget {
  const _LibraryStats({required this.books});

  final List<PersonalBook> books;

  @override
  Widget build(BuildContext context) {
    int count(BookStatus s) => books.where((b) => b.status == s).length;
    return StatGrid(
      tiles: [
        StatTile(
          label: 'Reading',
          value: '${count(BookStatus.reading)}',
          icon: Icons.auto_stories_outlined,
        ),
        StatTile(
          label: 'Completed',
          value: '${count(BookStatus.completed)}',
          icon: Icons.check_circle_outline,
        ),
        StatTile(
          label: 'Not started',
          value: '${count(BookStatus.notStarted)}',
          icon: Icons.bookmark_border,
        ),
        StatTile(
          label: 'In library',
          value: '${books.length}',
          icon: Icons.local_library_outlined,
        ),
      ],
    );
  }
}

class _TodayCard extends StatelessWidget {
  const _TodayCard({required this.stats, required this.onEditGoals});

  final ReadingStats stats;
  final VoidCallback onEditGoals;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final s = stats;
    final g = s.goals;
    return HealthCard(
      title: 'Today',
      actionLabel: g.hasAny ? null : 'Set goals',
      onAction: onEditGoals,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '${s.pagesToday} ${s.pagesToday == 1 ? 'page' : 'pages'} read',
            style: text.titleMedium?.copyWith(fontSize: 20),
          ),
          if (g.dailyPages != null) ...[
            const SizedBox(height: AppSpacing.sm),
            ThinProgressBar(value: s.dailyFraction ?? 0),
            const SizedBox(height: AppSpacing.xs),
            Text(
              s.dailyGoalMet
                  ? 'Daily goal reached (${g.dailyPages} pages)'
                  : '${s.pagesToday} of ${g.dailyPages} pages',
              style: text.bodySmall,
            ),
          ],
          if (g.weeklyPages != null) ...[
            const SizedBox(height: AppSpacing.md),
            ThinProgressBar(value: s.weeklyFraction ?? 0),
            const SizedBox(height: AppSpacing.xs),
            Text(
              s.weeklyGoalMet
                  ? 'Weekly goal reached (${g.weeklyPages} pages)'
                  : 'This week: ${s.pagesThisWeek} of ${g.weeklyPages} pages',
              style: text.bodySmall,
            ),
          ] else
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.xs),
              child: Text(
                'This week: ${s.pagesThisWeek} pages',
                style: text.bodySmall,
              ),
            ),
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              Icon(
                Icons.local_fire_department_outlined,
                size: 18,
                color: context.palette.textSecondary,
              ),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Text(
                  s.currentStreak == 0
                      ? 'No current streak'
                      : 'Streak: ${s.currentStreak} '
                            '${s.currentStreak == 1 ? 'day' : 'days'}',
                  style: text.bodyMedium,
                ),
              ),
              Text('Best ${s.longestStreak}', style: text.labelMedium),
            ],
          ),
        ],
      ),
    );
  }
}

class _CurrentlyReading extends StatelessWidget {
  const _CurrentlyReading({
    required this.books,
    required this.hasBooks,
    required this.onOpen,
    required this.onAdd,
  });

  final List<PersonalBook> books;
  final bool hasBooks;
  final ValueChanged<PersonalBook> onOpen;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return HealthCard(
      title: 'Currently reading',
      child: books.isEmpty
          ? EmptyHint(
              message: hasBooks
                  ? 'No book is marked as reading.'
                  : 'Your library is empty. Add your first book.',
              actionLabel: hasBooks ? 'Library' : 'Add',
              onAction: onAdd,
            )
          : Column(
              children: [
                for (final b in books)
                  InkWell(
                    onTap: () => onOpen(b),
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: AppSpacing.sm,
                      ),
                      child: Row(
                        children: [
                          BookCover(url: b.coverUrl, width: 36),
                          const SizedBox(width: AppSpacing.md),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  b.title,
                                  style: text.bodyLarge,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                const SizedBox(height: AppSpacing.xs),
                                if (b.progressFraction != null) ...[
                                  ThinProgressBar(value: b.progressFraction!),
                                  const SizedBox(height: 2),
                                ],
                                Text(
                                  b.progressPercent == null
                                      ? progressText(b)
                                      : '${progressText(b)} · '
                                            '${b.progressPercent}%',
                                  style: text.labelMedium,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}

class _NavTile extends StatelessWidget {
  const _NavTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final p = context.palette;
    return DashboardCard(
      onTap: onTap,
      child: Row(
        children: [
          Icon(icon, color: p.textPrimary),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: text.titleMedium?.copyWith(fontSize: 15)),
                Text(subtitle, style: text.bodySmall),
              ],
            ),
          ),
          Icon(Icons.chevron_right, color: p.textSecondary),
        ],
      ),
    );
  }
}
