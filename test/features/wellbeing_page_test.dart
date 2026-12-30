import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nokkam/app.dart';
import 'package:nokkam/core/theme/app_theme.dart';
import 'package:nokkam/data/providers.dart';
import 'package:nokkam/domain/models/nutrition.dart';
import 'package:nokkam/domain/models/screen_time.dart';
import 'package:nokkam/domain/models/usage_history.dart';
import 'package:nokkam/domain/repositories/repositories.dart';
import 'package:nokkam/features/wellbeing/wellbeing_page.dart';

import '../helpers/fakes.dart';

// All names and numbers are made-up fixtures. Repositories are in-memory
// fakes, so no test touches Android, a database or the network.

/// Wednesday 15 January 2025, 09:00 local time.
final _now = DateTime(2025, 1, 15, 9);
DateTime _d(int day) => DateTime(2025, 1, day);

AppUsage _app(String pkg, int minutes, {int opens = 1}) => AppUsage(
  packageName: pkg,
  label: 'App $pkg',
  foreground: Duration(minutes: minutes),
  opens: opens,
);

ScreenTimeAvailable _today({
  List<AppUsage>? apps,
  Duration? screen = const Duration(minutes: 200),
  List<UsageRun> runs = const [],
  Duration? aggregate,
}) => ScreenTimeAvailable(
  ScreenTimeDailySummary.fromApps(
    apps ?? [_app('maps', 30, opens: 2), _app('video', 90, opens: 3)],
    screenInteractive: screen,
    longRuns: runs,
    aggregateTotal: aggregate,
    asOf: _now,
  ),
);

UsageDay _day(int day, List<AppUsage> apps) =>
    UsageDay(day: _d(day), apps: apps);

class _FailingScreenTime implements ScreenTimeRepository {
  int loads = 0;
  bool fail = true;

  @override
  Future<ScreenTimeState> load() async {
    loads++;
    if (fail) throw StateError('boom');
    return _today();
  }

  @override
  Future<void> openUsageAccessSettings() async {}
}

class _Harness {
  _Harness({
    ScreenTimeState state = const ScreenTimePermissionMissing(),
    List<UsageDay> days = const [],
    List<UsageGoal> goals = const [],
    UsageAlertSettings settings = const UsageAlertSettings(),
    bool usageAccess = true,
    NotificationAccess access = NotificationAccess.granted,
    NotificationAccess afterRequest = NotificationAccess.granted,
    this._screenTimeOverride,
  }) : screenTime = FakeScreenTimeRepository(state),
       history = FakeUsageHistoryRepository(
         days: days,
         goals: goals,
         settings: settings,
       ),
       monitor = FakeUsageMonitorRepository(
         usageAccess: usageAccess,
         access: access,
         afterRequest: afterRequest,
       );

  final FakeScreenTimeRepository screenTime;
  final FakeUsageHistoryRepository history;
  final FakeUsageMonitorRepository monitor;
  final ScreenTimeRepository? _screenTimeOverride;

  List<Override> get _overrides => [
    clockProvider.overrideWithValue(() => _now),
    screenTimeRepositoryProvider.overrideWithValue(
      _screenTimeOverride ?? screenTime,
    ),
    usageHistoryRepositoryProvider.overrideWithValue(history),
    usageMonitorRepositoryProvider.overrideWithValue(monitor),
    habitRepositoryProvider.overrideWithValue(FakeHabitRepository()),
    priorityRepositoryProvider.overrideWithValue(FakePriorityRepository()),
    routineRepositoryProvider.overrideWithValue(FakeRoutineRepository()),
    personalGoalRepositoryProvider.overrideWithValue(
      FakePersonalGoalRepository(),
    ),
    healthRepositoryProvider.overrideWithValue(FakeHealthRepository()),
    workoutRepositoryProvider.overrideWithValue(FakeWorkoutRepository()),
    nutritionRepositoryProvider.overrideWithValue(
      FakeNutritionRepository(const NutritionDailySummary.empty()),
    ),
    settingsRepositoryProvider.overrideWithValue(FakeSettingsRepository()),
  ];

  void _size(WidgetTester tester, Size size) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Future<void> pump(
    WidgetTester tester, {
    WellbeingSection section = WellbeingSection.today,
    ThemeMode mode = ThemeMode.light,
    Size size = const Size(900, 2400),
    double textScale = 1,
  }) async {
    _size(tester, size);
    await tester.pumpWidget(
      ProviderScope(
        overrides: _overrides,
        child: MaterialApp(
          theme: AppTheme.light,
          darkTheme: AppTheme.dark,
          themeMode: mode,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: WellbeingPage(initialSection: section),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> pumpApp(WidgetTester tester) async {
    _size(tester, const Size(900, 3200));
    await tester.pumpWidget(
      ProviderScope(overrides: _overrides, child: const NokkamApp()),
    );
    await tester.pumpAndSettle();
  }
}

Future<void> _tap(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.tap(f);
  await tester.pumpAndSettle();
}

Future<void> _tapText(WidgetTester tester, String text) =>
    _tap(tester, find.text(text).first);

Future<void> _openTab(WidgetTester tester, String label) => _tap(
  tester,
  find.descendant(of: find.byType(TabBar), matching: find.text(label)),
);

void main() {
  group('Today', () {
    testWidgets('explains usage access before offering the settings button', (
      tester,
    ) async {
      final h = _Harness();
      await h.pump(tester);

      expect(find.text('Usage access needed'), findsOneWidget);
      expect(find.textContaining('Nothing is uploaded'), findsOneWidget);
      expect(find.textContaining('Permit usage access'), findsOneWidget);
      expect(h.screenTime.settingsOpened, 0);

      await _tapText(tester, 'Open Usage Access settings');
      expect(h.screenTime.settingsOpened, 1);
    });

    testWidgets('shows foreground time apart from screen-on time and runs', (
      tester,
    ) async {
      final h = _Harness(
        state: _today(
          runs: [
            UsageRun(
              packageName: 'video',
              label: 'App video',
              start: DateTime(2025, 1, 15, 8),
              end: DateTime(2025, 1, 15, 8, 40),
            ),
          ],
        ),
      );
      await h.pump(tester);

      expect(find.text('2h 00m'), findsOneWidget); // foreground total
      expect(find.text('Foreground app time'), findsOneWidget);
      expect(find.text('3h 20m'), findsOneWidget); // screen on
      expect(find.text('Screen on'), findsOneWidget);
      expect(find.text('App opens (approx.)'), findsOneWidget);
      expect(find.text('5'), findsOneWidget);
      expect(find.text('Longest run'), findsOneWidget);
      expect(find.text('40m'), findsWidgets);
      expect(find.text('Long continuous sessions'), findsOneWidget);
      expect(find.textContaining('08:00 to 08:40'), findsOneWidget);
      expect(find.textContaining('different from your total'), findsOneWidget);
    });

    testWidgets('lists the most used apps, largest first', (tester) async {
      final h = _Harness(state: _today());
      await h.pump(tester);
      expect(find.text('Most used today'), findsOneWidget);
      final video = tester.getTopLeft(find.textContaining('App video')).dy;
      final maps = tester.getTopLeft(find.textContaining('App maps')).dy;
      expect(video, lessThan(maps));
      expect(find.textContaining('3 opens'), findsOneWidget);
    });

    testWidgets('says plainly that events can be delayed and are approximate', (
      tester,
    ) async {
      final h = _Harness(state: _today());
      await h.pump(tester);
      expect(find.textContaining('late or in batches'), findsOneWidget);
      expect(find.textContaining('not exact'), findsOneWidget);
    });

    testWidgets('screen-on time shows a dash when Android gave none', (
      tester,
    ) async {
      final h = _Harness(
        state: _today(
          screen: null,
          runs: [
            UsageRun(
              packageName: 'video',
              label: 'App video',
              start: DateTime(2025, 1, 15, 8),
              end: DateTime(2025, 1, 15, 8, 20),
            ),
          ],
        ),
      );
      await h.pump(tester);
      expect(find.text('--'), findsOneWidget);
    });

    testWidgets('mentions a large gap against Android aggregate', (
      tester,
    ) async {
      final h = _Harness(state: _today(aggregate: const Duration(minutes: 60)));
      await h.pump(tester);
      expect(
        find.textContaining("Android's own daily summary"),
        findsOneWidget,
      );
    });

    testWidgets('empty day says nothing was recorded', (tester) async {
      final h = _Harness(state: _today(apps: const []));
      await h.pump(tester);
      expect(find.text('No app usage recorded yet today.'), findsOneWidget);
    });

    testWidgets('a read error shows a retry that works', (tester) async {
      final failing = _FailingScreenTime();
      final h = _Harness(screenTimeOverride: failing);
      await h.pump(tester);
      expect(find.text("Couldn't read screen time."), findsOneWidget);

      failing.fail = false;
      await _tapText(tester, 'Retry');
      expect(find.text("Couldn't read screen time."), findsNothing);
      expect(find.text('2h 00m'), findsOneWidget);
    });

    testWidgets('shows the daily target progress when one is set', (
      tester,
    ) async {
      final h = _Harness(
        state: _today(),
        goals: const [UsageGoal(target: Duration(hours: 3))],
      );
      await h.pump(tester);
      expect(find.text('Daily target'), findsOneWidget);
      expect(find.textContaining('2h 00m of 3h 00m'), findsOneWidget);
      expect(find.text('1h 00m left.'), findsOneWidget);
    });

    testWidgets('the Dashboard card and this page show the same total', (
      tester,
    ) async {
      final h = _Harness(state: _today());
      await h.pumpApp(tester);
      expect(find.text('2h 00m'), findsOneWidget); // dashboard card

      await tester.tap(find.byTooltip('Open navigation menu'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Digital Wellbeing'));
      await tester.pumpAndSettle();

      expect(find.text('Foreground app time'), findsOneWidget);
      expect(find.text('2h 00m'), findsOneWidget);
    });
  });

  group('History', () {
    final days = [
      for (var d = 9; d <= 15; d++)
        _day(d, [_app('video', 60 + d), _app('maps', 20)]),
    ];

    testWidgets('empty history explains how it begins', (tester) async {
      final h = _Harness(state: _today());
      await h.pump(tester, section: WellbeingSection.history);
      expect(find.textContaining('No history yet'), findsOneWidget);
    });

    testWidgets('states when history starts and never invents earlier data', (
      tester,
    ) async {
      final h = _Harness(state: _today(), days: days);
      await h.pump(tester, section: WellbeingSection.history);
      expect(find.textContaining('History starts on 9 Jan'), findsOneWidget);
      expect(
        find.textContaining('left blank rather than estimated'),
        findsOneWidget,
      );
      expect(find.textContaining('not zero usage'), findsOneWidget);
    });

    testWidgets('shows the daily average and app comparison', (tester) async {
      final h = _Harness(state: _today(), days: days);
      await h.pump(tester, section: WellbeingSection.history);
      expect(
        find.textContaining('a day over 7 days with data'),
        findsOneWidget,
      );
      expect(find.text('Apps compared'), findsOneWidget);
      expect(find.text('No earlier data'), findsWidgets);
    });

    testWidgets('every view renders', (tester) async {
      final h = _Harness(state: _today(), days: days);
      await h.pump(tester, section: WellbeingSection.history);
      for (final label in ['30 days', 'Weeks', 'Months', '7 days']) {
        await _tapText(tester, label);
        expect(tester.takeException(), isNull, reason: label);
        expect(find.text('Usage'), findsOneWidget, reason: label);
      }
      await _tapText(tester, 'Weeks');
      expect(find.textContaining('Monday to Sunday'), findsOneWidget);
    });
  });

  group('Targets', () {
    testWidgets('sets a daily target and syncs it to Android', (tester) async {
      final h = _Harness(state: _today());
      await h.pump(tester, section: WellbeingSection.goals);
      expect(
        find.textContaining('Set how much total app time'),
        findsOneWidget,
      );

      await _tapText(tester, 'Set daily target');
      await tester.enterText(find.byType(TextFormField), '150');
      await _tapText(tester, 'Save target');

      expect(h.history.goals.single.isTotal, isTrue);
      expect(h.history.goals.single.target, const Duration(minutes: 150));
      expect(h.monitor.synced.last.toMap()['dailyTargetMin'], 150);
      expect(find.textContaining('2h 00m of 2h 30m'), findsOneWidget);
    });

    testWidgets('validates the minutes', (tester) async {
      final h = _Harness(state: _today());
      await h.pump(tester, section: WellbeingSection.goals);
      await _tapText(tester, 'Set daily target');

      await tester.enterText(find.byType(TextFormField), '0');
      await _tapText(tester, 'Save target');
      expect(find.text('Choose from 1 to 1440 minutes'), findsOneWidget);

      await tester.enterText(find.byType(TextFormField), 'abc');
      await _tapText(tester, 'Save target');
      expect(find.text('Enter a whole number of minutes'), findsOneWidget);
      expect(h.history.goals, isEmpty);
    });

    testWidgets('adds an app target from apps NOKKAM has seen', (tester) async {
      final h = _Harness(state: _today());
      await h.pump(tester, section: WellbeingSection.goals);

      await _tapText(tester, 'Add');
      await _tap(tester, find.byType(DropdownButtonFormField<String>));
      await _tap(tester, find.text('App video').last);
      await tester.enterText(find.byType(TextFormField), '45');
      await _tapText(tester, 'Save target');

      final goal = h.history.goals.single;
      expect(goal.packageName, 'video');
      expect(goal.appLabel, 'App video');
      expect(goal.target, const Duration(minutes: 45));
      expect(h.monitor.synced.last.toMap()['appTargetsMin'], {'video': 45});
    });

    testWidgets('lists an app target with progress and removes it', (
      tester,
    ) async {
      final h = _Harness(
        state: _today(),
        goals: const [
          UsageGoal(
            packageName: 'video',
            appLabel: 'App video',
            target: Duration(minutes: 60),
          ),
        ],
      );
      await h.pump(tester, section: WellbeingSection.goals);
      expect(find.text('App video'), findsOneWidget);
      expect(find.textContaining('1h 30m of 1h 00m'), findsOneWidget);
      expect(find.text('30m over the target.'), findsOneWidget);

      await tester.tap(find.byTooltip('Remove App video'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Remove').last);
      await tester.pumpAndSettle();
      expect(h.history.goals, isEmpty);
      expect(h.monitor.synced.last.toMap()['appTargetsMin'], isEmpty);
    });

    testWidgets('enabling target alerts asks for notifications first', (
      tester,
    ) async {
      final h = _Harness(
        state: _today(),
        access: NotificationAccess.denied,
        afterRequest: NotificationAccess.granted,
      );
      await h.pump(tester, section: WellbeingSection.goals);
      expect(h.monitor.permissionRequests, 0);

      await _tap(tester, find.byType(Switch));
      expect(h.monitor.permissionRequests, 1);
      expect(h.history.settings.goalAlertsEnabled, isTrue);
    });
  });

  group('Alerts', () {
    testWidgets('start with the 15 and 2 minute defaults and an empty ignore '
        'list', (tester) async {
      final h = _Harness(state: _today());
      await h.pump(tester, section: WellbeingSection.alerts);
      expect(find.text('15 min'), findsOneWidget);
      expect(find.text('2 min'), findsOneWidget);
      expect(find.text('No apps ignored.'), findsOneWidget);
      expect(h.monitor.permissionRequests, 0, reason: 'never asks on its own');
    });

    testWidgets('turning alerts on asks for notification permission', (
      tester,
    ) async {
      final h = _Harness(
        state: _today(),
        access: NotificationAccess.denied,
        afterRequest: NotificationAccess.granted,
      );
      await h.pump(tester, section: WellbeingSection.alerts);
      await _tap(tester, find.byType(Switch).first);

      expect(h.monitor.permissionRequests, 1);
      expect(h.history.settings.continuousEnabled, isTrue);
      expect(h.monitor.synced.last.settings.continuousEnabled, isTrue);
    });

    testWidgets('does not ask again when notifications are already allowed', (
      tester,
    ) async {
      final h = _Harness(state: _today());
      await h.pump(tester, section: WellbeingSection.alerts);
      await _tap(tester, find.byType(Switch).first);
      expect(h.monitor.permissionRequests, 0);
      expect(h.history.settings.continuousEnabled, isTrue);
    });

    testWidgets('a denied prompt leaves alerts off and says why', (
      tester,
    ) async {
      final h = _Harness(
        state: _today(),
        access: NotificationAccess.denied,
        afterRequest: NotificationAccess.blocked,
      );
      await h.pump(tester, section: WellbeingSection.alerts);
      await _tap(tester, find.byType(Switch).first);

      expect(h.history.settings.continuousEnabled, isFalse);
      expect(h.monitor.synced, isEmpty);
      expect(
        find.textContaining('Notifications are off for NOKKAM'),
        findsOneWidget,
      );

      await _tapText(tester, 'Notification settings');
      expect(h.monitor.notificationSettingsOpened, 1);
    });

    testWidgets('blocked notifications skip the prompt and offer settings', (
      tester,
    ) async {
      final h = _Harness(state: _today(), access: NotificationAccess.blocked);
      await h.pump(tester, section: WellbeingSection.alerts);
      await _tap(tester, find.byType(Switch).first);
      expect(h.monitor.permissionRequests, 0);
      expect(h.history.settings.continuousEnabled, isFalse);
      expect(find.text('Notification settings'), findsWidgets);
    });

    testWidgets('without usage access alerts stay off and point to settings', (
      tester,
    ) async {
      final h = _Harness(state: _today(), usageAccess: false);
      await h.pump(tester, section: WellbeingSection.alerts);
      await _tap(tester, find.byType(Switch).first);

      expect(h.history.settings.continuousEnabled, isFalse);
      expect(find.textContaining('Turn on Usage access first'), findsOneWidget);
      await _tapText(tester, 'Open settings');
      expect(h.screenTime.settingsOpened, 1);
    });

    testWidgets('turning alerts off needs no permission', (tester) async {
      final h = _Harness(
        state: _today(),
        access: NotificationAccess.blocked,
        usageAccess: false,
        settings: const UsageAlertSettings(continuousEnabled: true),
      );
      await h.pump(tester, section: WellbeingSection.alerts);
      await _tap(tester, find.byType(Switch).first);
      expect(h.history.settings.continuousEnabled, isFalse);
      expect(h.monitor.synced.last.settings.continuousEnabled, isFalse);
    });

    testWidgets('the threshold and break are configurable', (tester) async {
      final h = _Harness(state: _today());
      await h.pump(tester, section: WellbeingSection.alerts);

      await _tap(tester, find.byTooltip('Increase Alert after'));
      expect(h.history.settings.thresholdMinutes, 20);
      await _tap(tester, find.byTooltip('Increase Counts as a break after'));
      expect(h.history.settings.minBreakMinutes, 3);
      expect(h.monitor.synced.last.toMap()['thresholdMin'], 20);
      expect(find.text('20 min'), findsOneWidget);
    });

    testWidgets('an invalid break is refused with a message', (tester) async {
      final h = _Harness(
        state: _today(),
        settings: const UsageAlertSettings(
          thresholdMinutes: 5,
          minBreakMinutes: 4,
        ),
      );
      await h.pump(tester, section: WellbeingSection.alerts);
      await _tap(tester, find.byTooltip('Increase Counts as a break after'));
      expect(
        find.text('The break must be shorter than the threshold.'),
        findsOneWidget,
      );
      expect(h.history.settings.minBreakMinutes, 4);
    });

    testWidgets('apps can be added to and removed from the ignore list', (
      tester,
    ) async {
      final h = _Harness(state: _today());
      await h.pump(tester, section: WellbeingSection.alerts);

      await _tapText(tester, 'Ignore an app');
      await _tapText(tester, 'App maps');
      expect(h.history.settings.ignoredPackages, {'maps'});
      expect(h.monitor.synced.last.toMap()['ignored'], ['maps']);
      expect(find.byType(InputChip), findsOneWidget);

      await tester.tap(find.byTooltip('Stop ignoring App maps'));
      await tester.pumpAndSettle();
      expect(h.history.settings.ignoredPackages, isEmpty);
    });

    testWidgets('explains the limits of background alerts', (tester) async {
      final h = _Harness(state: _today());
      await h.pump(tester, section: WellbeingSection.alerts);
      expect(find.text('How alerts work'), findsOneWidget);
      expect(find.textContaining('Alerts may arrive late'), findsOneWidget);
      expect(find.textContaining('does not wake the'), findsOneWidget);
      expect(find.textContaining('not your total for the day'), findsOneWidget);
    });

    testWidgets('status shows access, notifications and the last check', (
      tester,
    ) async {
      final h = _Harness(state: _today());
      h.monitor.currentStatus = UsageMonitorStatus(
        status: 'ok',
        lastCheckAt: DateTime(2025, 1, 15, 8, 5),
      );
      await h.pump(tester, section: WellbeingSection.alerts);
      expect(find.text('Allowed'), findsOneWidget);
      expect(find.text('Working'), findsOneWidget);
      expect(find.text('Today at 08:05'), findsOneWidget);
    });

    testWidgets('status reports revoked usage access', (tester) async {
      final h = _Harness(state: _today());
      h.monitor.currentStatus = const UsageMonitorStatus(
        status: 'no_usage_access',
      );
      await h.pump(tester, section: WellbeingSection.alerts);
      expect(
        find.textContaining('usage access was turned off'),
        findsOneWidget,
      );
    });
  });

  group('themes and layout', () {
    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      testWidgets('every tab renders in $mode', (tester) async {
        final h = _Harness(
          state: _today(
            runs: [
              UsageRun(
                packageName: 'video',
                label: 'App video',
                start: DateTime(2025, 1, 15, 8),
                end: DateTime(2025, 1, 15, 8, 40),
              ),
            ],
          ),
          days: [
            for (var d = 9; d <= 15; d++) _day(d, [_app('video', 60 + d)]),
          ],
          goals: const [UsageGoal(target: Duration(hours: 3))],
        );
        await h.pump(tester, mode: mode);
        for (final label in ['Today', 'History', 'Targets', 'Alerts']) {
          await _openTab(tester, label);
          expect(tester.takeException(), isNull, reason: label);
        }
      });
    }

    testWidgets('fits a narrow phone with large text', (tester) async {
      final h = _Harness(
        state: _today(),
        days: [
          for (var d = 9; d <= 15; d++) _day(d, [_app('video', 60 + d)]),
        ],
        goals: const [UsageGoal(target: Duration(hours: 3))],
      );
      await h.pump(tester, size: const Size(360, 780), textScale: 1.6);
      for (final label in ['Today', 'History', 'Targets', 'Alerts']) {
        await _openTab(tester, label);
        expect(tester.takeException(), isNull, reason: label);
      }
    });

    testWidgets('the permission explanation fits a narrow phone', (
      tester,
    ) async {
      final h = _Harness();
      await h.pump(tester, size: const Size(360, 780), textScale: 1.6);
      expect(tester.takeException(), isNull);
      expect(find.text('Usage access needed'), findsOneWidget);
    });
  });
}
