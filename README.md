# NOKKAM

Purpose. Progress. Perspective.

A personal, local-first LifeOS app for Android. Data stays on the device in a
SQLite database (Drift). State management uses Riverpod.

## Context

Background and decisions for anyone (or any agent) continuing this project.

### Product
NOKKAM is a personal LifeOS app for one user, targeting Android (tested target:
Samsung Galaxy S21 FE, Android 15). Modules: Health, Nutrition, Learning,
Discipline (habits and priorities), Digital Wellbeing, Insights and an AI
Assistant. All of these are built, along with the Dashboard, Settings and the
navigation drawer. The AI Assistant is off by default. It can answer with the
Google Gemini API free tier, called directly from the app, or with a backend you
provide. See the AI Assistant module section.

### Design rules
- Minimalist and editorial: thin borders instead of shadows, radii of 10-14 px,
  no gradients or decorative effects, outline icons, system font for now.
- Light: background `#F8F8F5`, surface `#FFFFFF`, primary `#315E49`, text
  `#20231F`, secondary `#777A73`, border `#E6E6DF`, muted `#F0F1EC`.
- Dark: background `#151916`, surface `#202722`, primary `#91B69C`, text
  `#E8EAE4`, secondary `#969C94`, border `#35413A`.
- Dark muted `#2A332D` and danger colours (`#A24A3F` light, `#D98C82` dark) were
  chosen by us because the brief did not specify them.
- Tokens: `core/theme/app_palette.dart`, `app_tokens.dart`, `app_typography.dart`.

### Toolchain
Flutter 3.50.4, Dart 3.14.4. The app imports `package:material_ui/material_ui.dart`
(from the original template) instead of `material.dart`. Keep that convention.

### Architecture decisions
- **State:** Riverpod 3 (`flutter_riverpod`). One provider per dashboard section
  so a change rebuilds only that section.
- **Persistence:** Drift over SQLite, local-first, no backend.
- **Layering:** widgets read providers and call repository interfaces in
  `domain/repositories`. Drift implementations are in `data/repositories`. Logic
  such as progress and weight validation lives in `domain/services`.
- **Routing:** plain `Navigator` with named routes (`core/router/app_routes.dart`).
  Destinations replace each other and keep the dashboard at the bottom of the
  stack, so Back always returns to it.
- **Dates:** per-day records use a local-calendar-day key (`dayKey()`), for
  example `2025-01-31`. Instants are stored as UTC and read back as local time.
- **Daily progress:** completed habits plus completed priorities, divided by
  their total, weighted equally. It deliberately ignores calories and screen
  time. The formula is behind `DailyProgressCalculator` so it can be replaced.
- **Day rollover:** `todayProvider` re-syncs when the app resumes. There are no
  timers, so a day change while the app stays open is not picked up until resume.
- **Screen time:** read on demand through a method channel, never polled. See
  the Digital Wellbeing module section for targets and history.
- **Health:** steps, distance, calories, sleep, weight, body fat and workouts
  can be imported from Health Connect (see the Health Connect section). Manual
  entry always works without it.
- **Nutrition:** see the Nutrition module section below.
- **AI Assistant:** a rule-based router picks the topics and period for a question
  locally, and a context builder reads only those figures from the database. The
  request goes to an `AiProvider`: Gemini (the default when it is configured), or
  a backend you run. The Gemini key is read from `.env` at build time and is
  compiled into the APK, so it is never in source or git. The mock provider
  exists only in debug builds. External requests need consent. See the AI
  Assistant module section.
- **No fake data:** production widgets never show sample values. Empty states
  are shown instead.
- **Dependencies:** `flutter_riverpod`, `drift`, `path_provider`, `path`,
  `file_picker` (food data import, Android system picker, no permission), plus
  dev-only `drift_dev` and `build_runner`. `sqlite3_flutter_libs` was removed
  because it is obsolete with sqlite3 3.x.

### Implemented behaviour worth knowing
- Tapping a habit opens its edit sheet, which also has Archive (history kept).
  There is no separate habit details screen.
- Priorities belong to a single day. Completing one is stored with a timestamp.
- Weight entries can be edited (original time kept if the day is unchanged) or
  deleted from the weight sheet. Values are validated per unit (kg 20-400,
  lb 44-880) and future dates are rejected.
- Quick actions: Add habit, Add priority, Log weight, Log workout and Log meal
  are real. Update reading progress and Quick note open placeholder pages.
- Theme choice (System, Light, Dark) is saved in the `app_settings` table.

### Health module
- One page with tabs: Overview, Body, Activity, Sleep, Workouts. Dashboard
  Health tiles open the matching tab; quick actions include Log workout.
- Weight, body fat, steps, distance (km), active minutes, calories burned and
  sleep all live in health_metrics (no second weight store). Workouts have
  their own workouts table. Height is in app_settings (height_cm).
- Daily-total types (steps, distance, active minutes, calories, sleep) hold one
  manual entry per day; saving again edits it. Weight and body fat can have many
  entries per day.
- When an imported and a manual value exist for a day, the imported one is the
  primary value and the manual one is shown next to it. They are never summed.
  Imported records are read-only.
- Weight keeps its original unit per record. Charts and averages convert to the
  unit of the latest weight entry.
- Charts are custom painted (`lib/shared/charts`, used by Health, Digital
  Wellbeing and Insights), no chart package.
- Health Connect: see the Health Connect section (package `health`, Android only).
- Schema 2 added workouts and health_metrics.external_id; the upgrade is
  covered by a test.

### Nutrition module
- One page with two tabs. Day: date navigator (any past day, not future),
  calories eaten against target, remaining or over, protein/carbs/fat/fibre
  with thin progress bars, and meals grouped as Breakfast, Lunch, Dinner,
  Snacks. History: days with entries (last 90) with totals; tap opens the day.
  The menu has Targets and Food library. The dashboard Nutrition card opens the
  page and the quick action "Log meal" opens the meal sheet directly.
- Targets are in grams (calories in kcal), all optional. They live in
  `nutrition_targets` and apply from the day they are saved, so past days keep
  their old targets. With no calorie target the page shows calories eaten and a
  "Set targets" prompt. No default target is ever assumed.
- **Unknown is not zero.** Every nutrient is nullable in `foods` and `meals`.
  Day totals add the known values only and the card says which nutrients are
  missing from how many entries. Importing treats blank, NA, N and Tr as unknown.
- **Entries are snapshots.** A meal row stores its own nutrient values plus
  quantity, serving label and serving size, the food id, and where it came from
  (`origin`: manual, custom or dataset, with `sourceName` and `sourceRef`).
  Editing or deleting a food or dataset never changes a logged meal. Editing the
  quantity or serving of a food entry rescales the saved values, not the
  current food. Deleting a food sets `meals.food_id` to null.
- Quantity can be fractional (1.5 idli). Every food also offers grams (or ml)
  directly. Serving sizes are never guessed: a serving exists only if the file
  or you supplied its size.
- **Log meal sheet.** A food entry shows a "Nutrition (per serving)" panel with
  calories highlighted and protein, carbs, fat and fibre beside them, each with
  its full name and unit (kcal or g). A line under the title says what the
  values cover, for example "For 1.5 × idli · 58 g". The per-100 reference (all
  five nutrients, from the stored values, not rounded) sits below it and is
  labelled "Per 100 g". Quantity is a minus / value / plus stepper. +/- changes a
  serving-based quantity by 1 serving and a gram or millilitre quantity by 10.
  The field stays editable and accepts decimals. The serving dropdown and the
  stepper sit side by side when the sheet is at least 420 dp wide, and stack on
  narrower phones. Nutrient summaries in the app (meal rows, food search,
  History) use full names, never P, C, F or Fi. Calculations are unchanged.
- **Bundled South Indian food dataset.** `assets/data/nokkam_south_indian_foods_v1.json`
  (282 foods, version 1.0.0) loads into the local database on first use of food
  search, and again only when its version changes. Its values are
  model-generated estimates, not laboratory-verified, and every dataset food is
  labelled "Estimate". Search matches English and Tamil names. Filters: diet
  (vegetarian, egg, non-vegetarian; schema 8 `foods.diet_type`) and category.
  Imports use the same `sourceRef` upsert as user files. Custom foods are never
  changed. Removing the dataset is not undone automatically.
- **Other food data.** The Food library lets you create custom foods (values per
  100 g/ml, or for one serving with its size) and import a CSV
  or JSON file. The importer asks for dataset name, version, publisher, licence
  and link, stores them in `food_datasets`, and every imported food keeps its
  code (`foods.source_ref`). Importing the same dataset name and version again
  updates foods by code (or name when there is no code). Deleting a dataset
  removes its foods only.
- Import rules (see `domain/services/food_import_parser.dart`): energy (kcal) is
  required; a row with a non-numeric value or an out-of-range value is skipped
  and listed with its reason. INDB-style files (food_code, food_name,
  energy_kcal, ..., servings_unit, unit_serving_energy_kcal) are understood.
  Their serving weight is calculated as per-serving energy / per-100 energy x 100,
  cross-checked against protein, and marked "derived" (shown with a leading ≈).
  Excel files must be saved as CSV first.
- **Data sources, checked on 2026-12-27 (not bundled):**
  - INDB (Indian Nutrient Databank, Anuvaad Solutions and Univ. of Edinburgh,
    Jaacks et al. 2024): github.com/lindsayjaacks/Indian-Nutrient-Databank-INDB-,
    file INDB.xlsx, 1,014 recipes, per 100 g and per serving. The repository has
    no LICENSE file, and the paper's licence text could not be fetched. Licence
    unverified. Its README says the underlying IFCT tables must be requested from
    the original source.
  - IFCT 2017 (ICMR-NIN, Hyderabad): raw ingredients, not cooked dishes. The
    book's notice allows personal-use reproduction with acknowledgement and
    forbids electronic storage to create a product without written permission
    from NIN. GitHub conversions exist (AGPL-3.0) but do not change NIN's
    rights.
  - Because of this, neither is bundled. Import a file only after confirming you
    may use it, and record its licence in the import form.
- Schema 3: new tables `food_datasets`, `foods`, `food_servings`; `meals` gained
  `food_id`, `quantity`, `serving_label`, `serving_base_amount`, `origin`,
  `source_name`, `source_ref`, and its five nutrient columns became nullable
  (SQLite cannot relax NOT NULL in place, so Drift rebuilds the table and copies
  every row unchanged). Covered by migration tests, including a schema 1 to 3
  chain.
### Learning module
- Pages (`lib/features/learning/`): dashboard, My library, Discover books,
  book details, Reading history (days, books, weekly and monthly summary) and
  Reading goals. The quick action "Update reading progress" opens the log
  reading sheet.
- Local first. The library, progress, sessions, goals, history and streaks use
  only the local database and work offline. Only Discover needs internet.
- Sessions are the source of truth for history, totals, goals and streaks.
  Editing or deleting a session never changes a book's current page, and
  setting the page by hand never adds or removes a session. Overlapping page
  ranges for the same book and day are refused, so pages are never counted
  twice. Deleting a book keeps its sessions (`book_id` becomes null and the
  title is kept), so totals and streaks do not change.
- Streaks count consecutive local days with any reading logged, independent of
  goals. The current streak stays alive through today until the day ends.
  Weeks start on Monday. Goals are pages per day and pages per week, with no
  defaults (empty means no goal).
- Google Books (`GoogleBooksApi`, `DriftBookCatalogRepository`):
  - Uses `GET https://www.googleapis.com/books/v1/volumes` with `q`,
    `startIndex`, `maxResults=20` and `printType=books`.
  - **An API key is required in practice.** A keyless request tested during
    development returned HTTP 429 "Queries per day" for a shared Google
    project. Create a free key in the Google Cloud console (enable "Books
    API"), then paste it in the app (Discover, key icon). It is stored on the
    device in `app_settings`. For development you can instead pass
    `--dart-define=GOOGLE_BOOKS_API_KEY=...`; the saved key wins. No key is in
    the source.
  - Searches are cached in `book_search_cache` (fresh for 24 hours, pruned
    after 30 days) and the volumes in `book_metadata_cache`. If a request
    fails, the saved copy is shown with a notice. Rate limits, bad keys,
    server errors, offline and empty results each have a clear message.
  - Catalogue data is copied into `personal_books` only when you add a book,
    and is never refreshed over your records.
  - Duplicates are detected by volume ID, ISBN-13 and ISBN-10.
  - The `INTERNET` permission is declared in the main Android manifest.
- Schema 4 (purely additive): `personal_books`, `reading_sessions`,
  `reading_goals`, `book_metadata_cache`, `book_search_cache`, plus indexes on
  status, title, session date and (book, date). Covered by a migration test.
- Limitations: cover images load from the network and are not stored, so they
  show a placeholder offline. Preview links are shown and can be copied, not
  opened (no `url_launcher`). There is no metadata refresh for books already
  in the library. The weekly goal is pages per week. The response parser was
  written from the documented schema and tested with fixtures, not against a
  live response, because the shared keyless quota was exhausted.

### Discipline module
Tabs: Today, Habits, Routines, Priorities, Goals, Insights. Today is a checklist
of what is scheduled for the day, one tap each.
- **Habits.** Name, description, category, frequency (every day or chosen
  weekdays) and start date. A habit can be paused (leaves daily lists, history
  kept) or archived (hidden, history kept, can be restored). Past days can be
  completed or cleared from the habit's history grid.
- **One scheduling rule.** `isScheduled(habit, day)` in
  `domain/services/habit_stats.dart` is used by the Dashboard list, the Today
  tab, streaks, completion percentage and Insights. A day is scheduled when it
  is on or after the start date and its weekday is selected.
- **Streaks.** Only scheduled days count. Unscheduled days neither break nor
  extend a streak, and a completion on one is ignored. Today is pending until
  completed and never breaks a streak. Completion percentage is completed
  scheduled days over scheduled days from the start date through today
  (today included, so it dips until the day's habits are done).
- **Routines.** Morning, evening or custom, with ordered steps. Steps reset each
  day because completion is stored per step and date. Order is changed with
  up and down buttons and saved. Removing a step or routine hides it and keeps
  its completion rows. Routines appear on the Discipline Today tab only and are
  not part of the Dashboard's daily progress.
- **Priorities.** Title, description, level, category, planned day and optional
  due date. Nothing rolls over: an unfinished past priority stays on its day and
  is marked Overdue (planned day or due date before today). Edit the planned day
  to move it. The Dashboard still shows priorities planned for today.
- **Goals.** Optional target date and milestones. Progress is completed over
  total milestones when milestones exist, otherwise a number you set (0 to 100,
  validated). A goal past its target and not achieved is marked Past target.
- **Insights.** Weekly summary (Monday to Sunday), six-week trend, per-habit
  consistency over 30 days and missed days over 14 days, from `buildInsights`.
- **Schema 5 (additive).** New columns on `habits` (category, weekday_mask,
  start_date, is_active) and `priorities` (description, level, due_date), and new
  tables `routines`, `routine_steps`, `routine_step_completions`,
  `personal_goals`, `goal_milestones`. Existing habits become daily
  (`weekday_mask = 127`) and `start_date` is filled from `created_at` in local
  time. No rows or completions are changed or removed. Covered by a schema 4 to
  5 migration test.
- **Limitations.** Days spent paused count as missed in a habit's stats after it
  resumes. Changing a habit's schedule or start date changes how past days are
  read. Goals can be archived but not deleted.

### Digital Wellbeing module
Screen time, history, targets and break alerts, all from Android's
UsageStatsManager through the one `usage_stats` method channel.

- **One path for every number.** `ScreenTimeRepository.load()` is used by the
  Dashboard card and the Digital Wellbeing page. Kotlin does the event maths
  (`UsageLogic.kt`) and the same filtering everywhere: the launcher, System UI
  and NOKKAM itself are left out of totals, history and alerts.
- **Three different measures.** Foreground app time (per app), screen-interactive
  time (display on, whatever is shown) and continuous runs (one app with no
  break of at least the minimum break, default 2 min). A run is never the daily
  total. App opens are derived from foreground events and labelled approximate.
- **Cross-check.** `queryEvents` is the source. `queryUsageStats` is read only
  to flag a large gap, because it buckets time differently.
- **History.** Schema 6 (additive): `usage_daily` (per day and app) and
  `usage_goals`; alert settings use new `usage.*` keys in `app_settings`. Today
  is stored on every read. Up to six earlier days Android still holds are added
  once and marked `android`. A stored day never shrinks, and days with no data
  stay blank, never zero. The page shows "History starts on ...".
- **Alerts without polling.** One inexact, non-waking `AlarmManager` alarm is
  armed at a time (`UsageMonitor.kt`). When it fires it makes one bounded
  `queryEvents` call, notifies if due, and arms the next alarm: when the open app
  would reach the threshold, otherwise an idle check every 15 min (30 min for
  target alerts only). A runtime `SCREEN_ON` receiver (registered in
  `NokkamApplication`) pulls the next check forward while the process is alive.
  A boot receiver re-arms the alarm. No foreground service, accessibility
  service or overlay. Alerts can be late, and Doze or battery restrictions can
  delay the alarm.
- **No repeat notifications.** Native state records the last alerted run (a run
  alerts once) and the day each target last notified (once per target per day).
  If notifications are blocked, nothing is marked as sent.
- **Permissions.** Usage access is explained before the settings button.
  `POST_NOTIFICATIONS` is requested only when an alert is turned on. Revoked
  access stops the checks and shows in the Alerts status.
- **Settings copy.** The database is the source of truth. Each change is pushed
  to Android (`syncConfig`) because the alarm can run with no Flutter engine.
- Kotlin logic is covered by JVM tests (`android/app/src/test`, run
  `android\gradlew.bat :app:testDebugUnitTest`; the first run needs network for
  JUnit).

### Insights module
One page, read-only, no schema change. A range picker (Week, Month, 3 months,
Custom up to 12 months) and the two periods being compared are always shown.

- **Ranges.** Week is the last 7 days against the 7 before. Month is this
  calendar month so far against the whole previous month. 3 months is this and
  the two previous calendar months against the three before. Custom is compared
  with the equal-length period just before it. Charts use daily points up to 31
  days, weekly up to 186 days, monthly beyond.
- **Data path.** `InsightsRepository.load(span)` reads both periods in one go.
  Meals, reading sessions, workouts, screen-time snapshots and habit completions
  are grouped by day in SQL. Health records go through `HealthRepository` and
  `DailyAggregator`, so the "which record wins" rule is the Health page's.
- **Rules live in `InsightsEngine`** (pure Dart, tested). Habit scheduling uses
  `isScheduled` and `calculateHabitStats` from `habit_stats.dart`.
- **Minimum data.** An average needs 3 days with data, a comparison needs that in
  both periods, weight needs 2 entries, consistency needs a range of 7 days.
  Below that the page says "Not enough data" and shows no delta.
- **Verdicts only where a direction is meaningful.** Habits, reading, steps,
  meal logging, calorie target (higher is better) and screen time (lower is
  better) can be improved or declined. Sleep, calories and weight are neutral.
  A change within 5% (3 points for percentages) is steady.
- **Today is left out** of steps, calories, calorie target and screen time,
  because the day is not over.
- **Goals are checked against their current values**, since reading goals and
  screen-time targets keep no history. Calorie targets do, and each day uses the
  target in effect on that day.
- **No combined scores or correlations.** Each metric stands alone.
- Screen time only exists for days NOKKAM stored, so a long range can have a
  late "history starts" date.

### AI Assistant module
Ask questions about your own data. **Off by default.** The assistant can use the
Gemini API free tier (set up below) or a backend you provide. Nothing is sent
until you turn it on and agree.

- **Flow.** Question, then `AiQuestionRouter` (fixed rules, no network) picks
  topics and a period, then `AiContextBuilder` reads only those topics from the
  local database and builds the request, then (after review) the provider
  answers. If the router is not confident it asks you to choose a topic or
  period and sends nothing. It never falls back to sending everything.
- **Topics.** Weight, sleep, steps, reading, habits, nutrition, screen time and
  a weekly summary. Periods: today, yesterday, last 7 days, this month, last 3
  months. A question with no period uses the last 7 days and the reply says the
  period was assumed. Figures come from `InsightsEngine`, `habit_stats.dart` and
  stored meals, so they match the rest of the app. Each request is independent:
  earlier messages are not sent.
- **Provider abstraction.** `AiProvider` (`send(AiRequest) -> AiReply`) in
  `domain/services/ai_provider.dart`. `AiProviderRegistry` lists what a build
  offers. Replace or add a provider in `aiProviderRegistryProvider`
  (`data/providers.dart`). Streaming can be added later as a second method.
- **Providers.** `RemoteAiProvider` (`data/ai/remote_ai_provider.dart`, plain
  `dart:io`, no new package) and `MockAiProvider` (`dev/mock_ai_provider.dart`).
  The mock answers on the device from the request's own figures, never uses the
  network, shows a MOCK badge, and is registered only when `kDebugMode` is true.
  Its constructor throws in a release build.
- **Gemini (default when configured).** `GeminiAiProvider`
  (`data/ai/gemini_ai_provider.dart`) calls the Gemini Developer API
  `generateContent` endpoint for `gemini-3.5-flash-lite` directly from the app,
  with `dart:io` only. The model is one constant (`geminiModelId`). The app
  never switches model or provider on its own. Free tier only: the request uses
  no grounding, Search, Maps, caching, batch or other tool, and the app never
  enables billing. The key is sent only in the `x-goog-api-key` header. The
  user message is the same JSON that "Data sent" shows.
- **Set up Gemini.**
  1. Create a Gemini API key in Google AI Studio for your Google project.
  2. Add it to `.env` in the project root: `GEMINI_API_KEY=<your key>`. The
     file is git-ignored. Never paste the key into source code.
  3. From `nokkam\`, run `.\tool\build_with_gemini.ps1` (release, the default).
     The release APK is written to `build\app\outputs\flutter-apk\app-release.apk`.
     The script reads the key and passes it to `flutter build apk` with
     `--dart-define`. It never prints the key. To run on a phone instead, use
     `.\tool\build_with_gemini.ps1 -Run -Device <device id>`. A plain
     `flutter run` does not include the key.
     Debug builds never receive the key. Flutter keeps debug code, including
     the key, in APK assets, so Gemini is unavailable in debug and the debug
     mock still works.
  4. Open AI Assistant, turn it on and agree to the consent page. AI settings
     shows the provider, the model and the setup status.
- **Key format.** Google issues both legacy `AIza...` keys and newer `AQ.` auth
  keys. The app and the script check only that the value is one token of
  printable ASCII with no spaces or quotes. They do not check a prefix or an
  exact length. Restrict the key to the Gemini API in Google AI Studio.
- **The key is inside the APK.** A key compiled into an app can be extracted by
  anyone who has the APK, and then used on your quota. Build only for your own
  device. Do not share the APK. If a key leaks, delete it in Google AI Studio and
  create a new one.
- **Gemini errors.** Each one is shown with a plain message and nothing is
  retried automatically: a rejected key (400 `API_KEY_INVALID`, 401, 403); a
  model that is not found or not on the free tier for the project (404); the
  free-tier quota or rate limit (429), where the message says to try later; a
  server error (5xx); no network; a reply that does not match the contract. The
  app does not fall back to another model or provider. Whether
  `gemini-3.5-flash-lite` is offered on your project's free tier must be checked
  in Google AI Studio. If it is not, the app says so.
- **Backend (optional).** `RemoteAiProvider` is still available. The backend URL
  is not in source: pass `--dart-define=NOKKAM_AI_BACKEND_URL=https://host` at
  build time. Without a Gemini key or a backend URL, a release build has no usable
  provider and the page says AI is not set up. Plain `http` is accepted in debug
  builds only. Redirects are not followed.
- **Authentication.** `AuthTokenSource` (`token() -> String?`) is sent as
  `Authorization: Bearer`. `NoAuthTokenSource` is the only implementation, so
  requests are unauthenticated. **A public backend without authentication is not
  production-ready.** Before deploying one, add abuse protection: per-install
  tokens, Firebase App Check or Play Integrity, rate limits and spend caps. Replace
  `authTokenSourceProvider` to plug one in.
- **Consent and control.** Turning AI on for an external provider opens a consent
  page that lists what is sent, what never is, and where. Consent is stored with a
  version (`aiConsentVersion`); raising it asks again. Turning AI off stops all
  requests and withdraws consent. `AiAssistantService.send` re-reads the settings
  immediately before every provider call, so a request prepared earlier is still
  blocked after AI is switched off. By default each external request is shown
  with its exact payload and needs a tap on Send (switchable in AI settings).
  Each question keeps a "Data sent" view of the payload it used.
- **What is sent.** The question, today's date, the period, and aggregates for the
  topics asked about (averages, counts, first/latest weight, requested nutrients
  as totals). Habit names are sent only for habit questions. Never sent: notes,
  food names, book titles or authors, app names, goal titles, raw rows, full
  history, or any account, device or location identifier.
- **Missing data.** Each section has `status` (`ok`, `partial`, `missing`) and a
  `note`. The app shows these notes itself under "Data limits", so they appear
  even if a provider leaves them out. No figure is estimated.
- **Storage.** Schema 7 (additive): `ai_conversations` and `ai_messages`
  (cascade delete) and one index. Settings use new `app_settings` keys
  (`ai_enabled`, `ai_external_consent_version`, `ai_review_before_send`,
  `ai_provider`). Conversations stay on the device and are never synced. "Clear
  conversation" deletes only the selected conversation and its messages, after
  confirmation.
- **Retries.** One attempt per call. A failed request shows the reason and a
  "Try again" button that resends the same payload. Nothing is retried
  automatically.

#### Backend contract (version 1)
`POST {NOKKAM_AI_BACKEND_URL}/v1/assistant/respond`, `Content-Type:
application/json`. Timeouts: 10 s to connect, 40 s for the response. Responses
over 256 KB are rejected.

Request (this is exactly what the "Data sent" view shows):

```json
{
  "schemaVersion": 1,
  "question": "How has my sleep changed?",
  "today": "2025-01-15",
  "topics": ["sleep"],
  "period": {"label": "Last 7 days", "from": "2025-01-09", "to": "2025-01-15",
             "days": 7, "comparedFrom": "2025-01-02", "comparedTo": "2025-01-08"},
  "context": {
    "sleep": {"status": "ok", "note": "optional text",
              "data": {"averageMinutesPerNight": 425, "nightsRecorded": 6,
                       "previousAverage": 410, "change": 15, "trend": "higher"}}
  },
  "rules": ["Answer only from the figures in \"context\". ..."]
}
```

`context.<topic>.data` keys by topic: `sleep` (`averageMinutesPerNight`,
`nightsRecorded`, `sleepMinutes` for a single day), `steps`
(`averageStepsPerDay`, `daysRecorded`, `steps`), `screenTime`
(`averageMinutesPerDay`, `daysRecorded`, `dailyTargetMinutes`,
`screenMinutes`), `reading` (`averagePagesPerDay`, `daysWithReading`,
`periodDays`, `dailyGoalPages`, `pages`, `sessions`, `minutes`), `habits`
(`completionPercent`, `daysWithScheduledHabits`, `mostMissed[]` with `name`,
`scheduledDays`, `completedDays`, `missedDays`), `weight` (`unit`, `entries`,
`first`, `latest`, `change`, or `weight` for one day), `nutrition`
(`mealsLogged`, `total{}` for one day or `daysWithMeals`, `periodDays`,
`averagePerLoggedDay{}` for a range, `calorieTarget`; nutrient keys
`caloriesKcal`, `proteinG`, `carbsG`, `fatG`, `fibreG`). Comparison fields
(`previousAverage`, `change`, `changePercent`, `trend`) appear only when both
periods have at least 3 days of data. `trend` is `improved`, `declined`,
`steady`, `higher` or `lower`; neutral metrics (sleep, calories, weight) are
never improved or declined.

Success, `200`:

```json
{
  "summary": "Short answer, required, non-empty.",
  "facts": ["Statements taken from the figures."],
  "suggestions": ["Optional, non-medical ideas."],
  "limitations": ["Anything missing or uncertain."]
}
```

Lists are optional, each item is a string, at most 8 items are kept, and text is
capped at 1,200 characters. Anything else is treated as an unreadable reply.

Errors: the status decides the message, and an optional body
`{"error": {"code": "snake_case_code", "message": "..."}}` adds a short code.
`400`/`413`/`422` bad request, `401`/`403` not accepted by the service, `429` rate
limited (an integer `Retry-After` in seconds is shown), `5xx` service problem.
Network failure and timeouts are reported separately. Error bodies are never
shown or logged.

The backend should enforce its own system prompt and ignore `rules` as the only
safeguard, validate the schema, cap sizes, and apply the abuse protection above.

### Settings and Profile module
Settings is a short list. Each section opens its own page: Profile, Appearance,
Preferences, Goals, Integrations, Data and About.

- **Profile.** Display name (optional, 50 characters, no control characters)
  and height. Height is the existing `height_cm` setting, edited on this page
  or the Health page. Date of birth is not collected.
- **Appearance.** Light, dark or follow the system. Same palette as before.
- **Preferences.** Metric or imperial sets the default unit for new weight
  entries only. Existing records keep their unit, and Insights is unchanged.
  Week start and daily reminders are not included.
- **Goals.** Calories and fibre are read and written through
  `NutritionRepository.saveTargets` (dated from today, macros kept). Steps are
  stored in `app_settings` (`goals.steps_daily`) and read by Health (activity
  tab) and Insights ("Steps target reached on X of Y days"). Reading goal uses
  `ReadingGoalRepository`. Screen time uses the total goal in
  `UsageHistoryRepository`. No value is stored twice.
- **Integrations.** Health Connect (status, connect, sync, disconnect), the
  bundled food dataset status, usage access, and notification permission, with
  buttons that open the system settings or request permission. Wearables show
  "Not available".
- **Data.**
  - Database: file name, size, schema version.
  - Export: one JSON file (`format: nokkam-export`, `formatVersion: 1`) with
    app version, schema version and export time. Shared through the system
    share sheet. Nothing is uploaded. Includes every module's rows and
    settings, except the Google Books key. Excludes the book search and
    metadata caches. The file stays in the app cache until the system clears it.
  - Clear one module: lists each row count, then asks to confirm. Other
    modules and settings are kept. AI clears conversations only, not consent.
  - Clear everything and reset settings: lists every count and requires typing
    DELETE. Removes all rows, the caches and all settings, including the saved
    Google Books key.
  - Deletes run in one transaction, children before parents.
- **About.** Name, version (from the platform) and privacy statements.

Dependencies added for this module: `share_plus` (system share sheet) and
`package_info_plus` (app version). `flutter pub add` also moved nine transitive
packages to newer compatible versions.

### Health Connect
- **Package and scope.** `health` (CARP) 14.0.0 through `HealthConnectDataSource`.
  Android only. Read access only, for steps, distance, calories burned, sleep,
  weight, body fat and workouts. Each kind is a separate permission.
- **Setup.** `compileSdk` 37 and `minSdk` 26 (the plugin requires them, so
  Android 7 devices are dropped). MainActivity extends `FlutterFragmentActivity`.
  The manifest declares the seven read permissions, Health Connect `<queries>`,
  and two privacy entry points that open the in-app privacy page
  (`lib/features/health/health_privacy_page.dart`): a `VIEW_PERMISSION_USAGE`
  alias for Android 14 and later, and a `ACTION_SHOW_PERMISSIONS_RATIONALE`
  alias for Android 13 and lower. Replace its `healthPrivacyPolicyUrl` constant
  with a hosted policy before release.
- **Permissions.** The sleep tab asks for `READ_SLEEP` on its own. The Health
  page card still asks for every data type at once. Revoked permissions are
  detected on the next check, and the kind is then not read.
- **Sleep.** Read as sessions (`sleep_sessions` table, schema 9), each with its
  start, end, wake date (local day it ended), asleep minutes, origin app and
  stages when the source gives them. For each wake day the longest session is
  the main sleep and the others are naps. A session that overlaps a counted one
  by 30% or more of the shorter one is kept but not counted. The daily total is
  main sleep plus naps and is stored as `sleep-day:<date>`. The Sleep tab shows
  the breakdown.
- **Sync.** Only when the user taps Sync now. The first sync reads the last 30
  days. Daily totals and sleep sessions are re-read for a window each time (sleep
  also reads one day earlier for overnight sessions). Weight, body fat and
  workouts use a changes token after the first sync, so deletions are applied.
  Without a usable token they are read over the window again.
- **Storage and duplicates.** Imported rows have source `healthConnect` and an
  `externalId` (the record id, or `day:<kind>:<date>` for daily totals). A sync
  updates a row with the same source and id, so repeats never duplicate.
  Imported metrics, workouts and sleep sessions keep `origin_app`. Manual rows
  are never changed or removed by a sync. Daily values follow the existing
  `DailyAggregator` rule: imported beats manual, and the two are never added
  together.
- **Legacy sleep totals (schema 8).** Old imported daily sleep rows
  (`day:sleep:<date>`) are kept. A wake day that gets sessions in schema 9 uses
  the session total, and its old row is removed. Days with no sessions keep their
  old total. Before the upgrade, the app copies the database to
  `nokkam.sqlite.v8.bak` in the documents folder. To roll back, close the app,
  restore that file over `nokkam.sqlite`, and install the previous build.
- **Failures.** A kind that cannot be read is not reconciled, so its imported
  rows stay. The last successful sync time only moves forward when every
  granted kind was read. A failed start of the Health Connect plugin can be
  retried from the card without restarting the app.
- **Disconnect.** Revokes access and forgets the token. Imported rows stay.
- **Not verified yet.** Nothing here has run on a phone or against Health
  Connect. The privacy page and the Health Connect settings shortcut
  (`openHealthConnectSettings`) need a device check.

### Status
- **Modules built:** Dashboard, Health, Nutrition, Learning, Discipline, Digital
  Wellbeing, Insights, AI Assistant and Settings (Profile, Appearance,
  Preferences, Goals, Integrations, Data, About). Health Connect import and the
  bundled food dataset were added after that and are not yet verified on a
  device (see Known limitations).
- **Schema version:** 8. Schema 8 added `foods.diet_type` (additive). Before any
  upgrade from an older schema, the database file is copied to
  `nokkam.sqlite.v<N>.bak` in the app's documents folder.
- **Latest round:** Log meal sheet redesign and the launcher icon from
  `assets/data/logo.png`. `flutter analyze` is clean, all 726 tests pass, and the
  debug APK builds with the new icon. Neither change has run on a phone.
- `flutter analyze`: no issues. `flutter test`: 726 tests pass (domain,
  in-memory SQLite repositories, widget tests with fake repositories). Existing
  tests were adjusted, not removed: the schema-version assertion (6 to 7, then
  7 to 8), the drawer test (opens the AI Assistant page), the theme test (taps
  Appearance first), the Health page empty-state text, and the migration
  setups for schemas 3 to 5, which now create a legacy `foods` table because a
  real database has one. One placeholder test for the removed Health Connect
  stub was deleted. No tests were added for the AI Assistant, Settings, Health
  Connect or food dataset modules, by request.
- Kotlin: 42 JVM unit tests passed in the Digital Wellbeing round. They were not
  rerun afterwards, and no Kotlin has changed since.
- **Builds:** `flutter build apk --debug` and `--release` both succeed. The debug
  build with Health Connect (compileSdk 37, `health` 14.0.0) succeeded after
  the schema 8 and Health Connect changes.
  `build_with_gemini.ps1` builds the release APK with the Gemini key (verified).
  The script then removes cached copies of the key from `.dart_tool` and
  `build`. The release APK holds the key only in its native `libapp.so`
  libraries. It contains no `MockAiProvider`. The debug build contains the mock
  and no Gemini key.
- **AI Assistant:** Gemini provider (`gemini-3.5-flash-lite`) is built in and
  registered first. The key format check accepts `AQ.` and `AIza` keys. Not
  verified against the live API: no request has been made, and the app has not
  been run on a device with the key. Error mapping follows the documented HTTP
  and status codes. No backend has been built or tested against.
- **Settings:** not verified on a device. The share sheet, export file, clear
  dialogs, and Usage Access and notification status were not exercised.
- **Not verified on a physical device:** layout of every module in both themes,
  persistence across app restarts, the Usage Access permission flow and numbers,
  Digital Wellbeing notification timing and Doze behaviour, the AI consent and
  "Data sent" flows, and the schema 5 to 7 migration on a real database.

### Known limitations and next steps
- Settings deferred by decision: restore/import, week start day, daily reminders,
  date of birth, and a display name on the Dashboard greeting.
- Gemini: run one question on the phone with the real key and confirm the reply
  and error messages. Confirm that `gemini-3.5-flash-lite` is offered on your
  project's free tier. Debug builds have no Gemini key by design. Anyone with
  the release APK can extract the key. Keep the APK private and restrict the key
  to the Gemini API in Google AI Studio.
- Health Connect has not been run on a phone yet. Data sources and priority
  lists in Health Connect decide which app's steps and sleep count.
- Imported Health Connect records do not store the name of the app that wrote
  them (no column for it). They are marked as Health Connect only.
- Nutrition values in the bundled dataset are estimates, not verified data.
- The Log meal sheet layout has not been checked on a phone, and it has not been
  compared with a design mockup (none was received).
- Build and host an AI backend that follows the contract in the AI Assistant
  section, with authentication and abuse protection before any public
  deployment.
- Web, Windows and iOS are not supported targets (native SQLite and the Android
  usage-stats channel).
- Keep the project outside OneDrive-synced folders if possible. OneDrive locks
  files in `build/` and breaks `flutter run`.
- Change the application ID (`com.example.nokkam`) before publishing.

### Working agreements
- Inspect before changing. Ask when requirements are unclear. Explain the
  approach before significant changes. Do not change unrelated code.
- Run `dart format`, `flutter analyze` and `flutter test` before finishing, and
  do not claim something works unless it was verified.

## Project layout

```
lib/
  core/       theme (palette, tokens, typography), router, date/format utils
  domain/     models, repository interfaces, pure services (progress, validation)
  data/       Drift database, repository implementations, providers
  features/   dashboard, discipline, health, learning, nutrition, settings, shell
test/         domain, data (in-memory SQLite) and widget tests
```

Business logic lives in `domain/services`. Widgets only read providers and call
repositories.

## Common commands

```
flutter pub get
flutter analyze
flutter test
dart format lib test
```

## Code generation (Drift)

`lib/data/database/app_database.g.dart` is generated and committed. Regenerate
it whenever you change tables or queries in `app_database.dart`:

```
dart run build_runner build
```

During development, keep it running:

```
dart run build_runner watch
```

If outputs get out of sync, rebuild from scratch:

```
dart run build_runner clean
dart run build_runner build
```

## Changing the database schema

1. Edit the tables in `lib/data/database/app_database.dart`.
2. Increase `schemaVersion`.
3. Add an `if (from < N) { ... }` step in `migration.onUpgrade` that applies the
   change (`m.addColumn`, `m.createTable`, ...). Never edit past steps.
4. Run `dart run build_runner build`.
5. Add or update a test that opens the old shape and upgrades it.

Drift can also generate step-by-step migration helpers and schema snapshots
(`dart run drift_dev schema dump`, `dart run drift_dev make-migrations`). Adopt
those once the first real migration is needed. See https://drift.simonbinder.eu/migrations/.

## Android notes

- **Screen time** uses Android's Usage Access (`PACKAGE_USAGE_STATS`). The user
  grants it in system settings; the app explains why before opening that screen.
  Usage is read on demand (app start, pull to refresh, app resume). The only
  background work is one inexact alarm for usage alerts (see Digital Wellbeing
  above), and only while an alert is turned on. The native code is in
  `android/.../` (`MainActivity.kt`, `UsageLogic.kt`, `AlertLogic.kt`,
  `UsageSource.kt`, `UsageMonitor.kt`), exposed on the
  `com.example.nokkam/usage_stats` method channel.
- **Health Connect** is integrated through the `health` package (see the Health
  Connect section). It has not been run on a phone yet.
- **Release signing.** Release builds use the key in `android/key.properties`,
  which is ignored by Git. Without that file, `assembleRelease` and
  `bundleRelease` stop with an error, so the debug key is never used for a
  release. Create the key once, keep it outside the repository and OneDrive,
  and back it up. Losing it means users cannot update the app in place.

  ```powershell
  New-Item -ItemType Directory -Force C:\Users\skumar\NokkamKeys | Out-Null
  keytool -genkeypair -v -keystore C:\Users\skumar\NokkamKeys\nokkam-release.jks `
    -alias nokkam -keyalg RSA -keysize 2048 -validity 10000
  Copy-Item android\key.properties.example android\key.properties
  # Edit android\key.properties: set storePassword, keyPassword and storeFile.
  # android/.gitignore already ignores key.properties, *.jks and *.keystore.
  ```

  Back up `nokkam-release.jks` and both passwords in a password manager, and keep
  one copy offline. Check the signature afterwards with
  `apksigner verify --print-certs build\app\outputs\flutter-apk\app-release.apk`.
  The certificate must match the one on the phone before an update installs.
- **Application ID** is still `com.example.nokkam`. Change it before publishing.
- **App icon** is generated from `assets/data/logo.png`. The image is flattened
  to RGB (iOS rejects an alpha channel) and resized into
  `android/app/src/main/res/mipmap-*/ic_launcher.png` (48 to 192 px) and into
  `ios/Runner/Assets.xcassets/AppIcon.appiconset` (sizes from its
  `Contents.json`). The whole logo, including the wordmark, is the icon. Web
  icons are unchanged.

## Fonts

The system font is used. All typography is in
`lib/core/theme/app_typography.dart`. To adopt Inter or Manrope, bundle the font
files, declare them in `pubspec.yaml` and set `AppTypography.fontFamily`.
