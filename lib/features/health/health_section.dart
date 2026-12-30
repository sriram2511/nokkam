/// The tabs of the Health page. Passed as a route argument so other screens
/// (such as the dashboard tiles) can open a specific one.
enum HealthSection {
  overview('Overview'),
  body('Body'),
  activity('Activity'),
  sleep('Sleep'),
  workouts('Workouts');

  const HealthSection(this.label);
  final String label;
}
