import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_palette.dart';
import '../../core/theme/app_tokens.dart';
import '../../core/utils/date_utils.dart';
import '../../data/providers.dart';
import '../../domain/models/book.dart';
import '../../domain/services/reading_stats.dart';
import '../dashboard/widgets/dashboard_primitives.dart';
import '../health/widgets/health_common.dart';
import 'book_details_page.dart';
import 'providers/learning_providers.dart';
import 'sheets/log_reading_sheet.dart';
import 'widgets/learning_common.dart';

/// All logged sessions by day and by book, with weekly and monthly totals.
/// Everything here comes from the sessions alone.
class ReadingHistoryPage extends ConsumerWidget {
  const ReadingHistoryPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final sessions = ref.watch(allSessionsProvider);
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Reading history'),
          shape: Border(bottom: BorderSide(color: p.border)),
          bottom: TabBar(
            labelColor: p.textPrimary,
            unselectedLabelColor: p.textSecondary,
            indicatorColor: p.primary,
            dividerColor: p.border,
            tabs: const [
              Tab(text: 'Days'),
              Tab(text: 'Books'),
              Tab(text: 'Summary'),
            ],
          ),
        ),
        floatingActionButton: FloatingActionButton(
          tooltip: 'Log reading',
          onPressed: () => showLogReadingSheet(context),
          child: const Icon(Icons.add),
        ),
        body: sessions.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, _) => Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: InlineError(
              message: "Couldn't load your history.",
              onRetry: () => ref.invalidate(allSessionsProvider),
            ),
          ),
          data: (list) {
            if (list.isEmpty) {
              return const Center(
                child: Padding(
                  padding: EdgeInsets.all(AppSpacing.xl),
                  child: Text(
                    'No reading logged yet. Tap + to log your first session.',
                    textAlign: TextAlign.center,
                  ),
                ),
              );
            }
            return TabBarView(
              children: [
                _DaysTab(sessions: list),
                _BooksTab(sessions: list),
                _SummaryTab(sessions: list),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _DaysTab extends ConsumerWidget {
  const _DaysTab({required this.sessions});

  final List<ReadingSession> sessions;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = ref.watch(clockProvider)();
    final text = Theme.of(context).textTheme;
    final byDay = <DateTime, List<ReadingSession>>{};
    for (final s in sessions) {
      byDay.putIfAbsent(dateOnly(s.date), () => []).add(s);
    }
    final days = ReadingStats.dailyTotals(sessions);
    return LearningScroll(
      children: [
        for (final d in days)
          DashboardCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${relativeDayLabel(d.day, today)} · '
                        '${formatLongDate(d.day)}',
                        style: text.titleMedium?.copyWith(fontSize: 15),
                      ),
                    ),
                    Text('${d.pages} pages', style: text.labelMedium),
                  ],
                ),
                for (final s in byDay[d.day]!)
                  SessionTile(session: s, today: today),
              ],
            ),
          ),
      ],
    );
  }
}

class _BooksTab extends ConsumerWidget {
  const _BooksTab({required this.sessions});

  final List<ReadingSession> sessions;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = ref.watch(clockProvider)();
    final text = Theme.of(context).textTheme;
    final books = ReadingStats.byBook(sessions);
    return LearningScroll(
      children: [
        for (final b in books)
          DashboardCard(
            onTap: b.bookId == null
                ? null
                : () => Navigator.of(context).push<void>(
                    MaterialPageRoute(
                      builder: (_) => BookDetailsPage(bookId: b.bookId!),
                    ),
                  ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        b.title,
                        style: text.titleMedium?.copyWith(fontSize: 15),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${b.sessions} ${b.sessions == 1 ? 'session' : 'sessions'}'
                        ' · last read ${relativeDayLabel(b.lastRead, today)}'
                        '${b.bookId == null ? ' · removed from library' : ''}',
                        style: text.bodySmall,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Text('${formatInt(b.pages)} pages', style: text.labelMedium),
              ],
            ),
          ),
      ],
    );
  }
}

class _SummaryTab extends ConsumerWidget {
  const _SummaryTab({required this.sessions});

  final List<ReadingSession> sessions;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = dateOnly(ref.watch(clockProvider)());
    final weekStart = ReadingMath.weekStart(now);
    final lastWeekStart = DateTime(
      weekStart.year,
      weekStart.month,
      weekStart.day - 7,
    );
    final lastWeekEnd = DateTime(
      weekStart.year,
      weekStart.month,
      weekStart.day - 1,
    );
    final monthStart = DateTime(now.year, now.month);
    final lastMonthStart = DateTime(now.year, now.month - 1);
    final lastMonthEnd = DateTime(now.year, now.month, 0);

    PeriodSummary sum(DateTime a, DateTime b) =>
        ReadingStats.summarise(sessions, from: a, to: b);
    final stats = ReadingStats.compute(sessions, today: now);

    return LearningScroll(
      children: [
        _PeriodCard('This week', sum(weekStart, now)),
        _PeriodCard('Last week', sum(lastWeekStart, lastWeekEnd)),
        _PeriodCard('This month', sum(monthStart, now)),
        _PeriodCard('Last month', sum(lastMonthStart, lastMonthEnd)),
        HealthCard(
          title: 'All time',
          child: StatGrid(
            tiles: [
              StatTile(label: 'Pages read', value: formatInt(stats.totalPages)),
              StatTile(
                label: 'Sessions',
                value: formatInt(stats.totalSessions),
              ),
              StatTile(
                label: 'Current streak',
                value: '${stats.currentStreak}',
                caption: stats.currentStreak == 1 ? 'day' : 'days',
              ),
              StatTile(
                label: 'Longest streak',
                value: '${stats.longestStreak}',
                caption: stats.longestStreak == 1 ? 'day' : 'days',
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _PeriodCard extends StatelessWidget {
  const _PeriodCard(this.title, this.summary);

  final String title;
  final PeriodSummary summary;

  @override
  Widget build(BuildContext context) {
    final s = summary;
    final range = s.from == s.to
        ? formatShortDate(s.from)
        : '${formatShortDate(s.from)} to ${formatShortDate(s.to)}';
    return HealthCard(
      title: title,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(range, style: Theme.of(context).textTheme.labelMedium),
          const SizedBox(height: AppSpacing.sm),
          StatGrid(
            tiles: [
              StatTile(label: 'Pages', value: formatInt(s.pages)),
              StatTile(label: 'Sessions', value: formatInt(s.sessions)),
              StatTile(label: 'Days read', value: '${s.daysRead}'),
              StatTile(
                label: 'Time',
                value: s.minutes == 0 ? '--' : '${s.minutes} min',
              ),
            ],
          ),
        ],
      ),
    );
  }
}
