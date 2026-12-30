/// Which unit system new entries default to. It never changes a stored
/// record: each record keeps the unit it was saved with.
enum UnitSystem {
  metric('Metric', 'kg'),
  imperial('Imperial', 'lb');

  const UnitSystem(this.label, this.weightUnitLabel);

  final String label;

  /// The weight unit label this system defaults to, as stored on records.
  final String weightUnitLabel;

  /// Missing or unknown values fall back to metric, the app's first default.
  static UnitSystem fromName(String? name) =>
      UnitSystem.values.firstWhere((u) => u.name == name, orElse: () => metric);
}
