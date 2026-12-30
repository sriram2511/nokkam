/// The five nutrients NOKKAM tracks.
enum NutrientKind {
  calories('Calories', 'kcal'),
  protein('Protein', 'g'),
  carbs('Carbs', 'g'),
  fat('Fat', 'g'),
  fibre('Fibre', 'g');

  const NutrientKind(this.label, this.unit);
  final String label;
  final String unit;
}

/// Nutrient amounts. A null value means "unknown", never zero.
class Nutrients {
  const Nutrients({
    this.calories,
    this.proteinG,
    this.carbsG,
    this.fatG,
    this.fibreG,
  });

  static const unknown = Nutrients();

  final double? calories;
  final double? proteinG;
  final double? carbsG;
  final double? fatG;
  final double? fibreG;

  double? valueOf(NutrientKind kind) => switch (kind) {
    NutrientKind.calories => calories,
    NutrientKind.protein => proteinG,
    NutrientKind.carbs => carbsG,
    NutrientKind.fat => fatG,
    NutrientKind.fibre => fibreG,
  };

  bool get isUnknown => NutrientKind.values.every((k) => valueOf(k) == null);

  /// Multiplies every known value by [factor]. Unknown values stay unknown.
  Nutrients scaled(double factor) {
    double? s(double? v) => v == null ? null : v * factor;
    return Nutrients(
      calories: s(calories),
      proteinG: s(proteinG),
      carbsG: s(carbsG),
      fatG: s(fatG),
      fibreG: s(fibreG),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is Nutrients &&
      other.calories == calories &&
      other.proteinG == proteinG &&
      other.carbsG == carbsG &&
      other.fatG == fatG &&
      other.fibreG == fibreG;

  @override
  int get hashCode => Object.hash(calories, proteinG, carbsG, fatG, fibreG);

  @override
  String toString() =>
      'Nutrients(kcal: $calories, P: $proteinG, C: $carbsG, F: $fatG, '
      'Fi: $fibreG)';
}

/// Sums of the known values for a set of entries, plus how many entries had
/// no value for each nutrient. An unknown value is never counted as zero.
class NutrientTotals {
  const NutrientTotals({
    this.sums = const Nutrients(
      calories: 0,
      proteinG: 0,
      carbsG: 0,
      fatG: 0,
      fibreG: 0,
    ),
    this.entryCount = 0,
    this.missing = const {},
  });

  factory NutrientTotals.of(Iterable<Nutrients> items) {
    final sums = {for (final k in NutrientKind.values) k: 0.0};
    final missing = {for (final k in NutrientKind.values) k: 0};
    var count = 0;
    for (final n in items) {
      count++;
      for (final k in NutrientKind.values) {
        final v = n.valueOf(k);
        if (v == null) {
          missing[k] = missing[k]! + 1;
        } else {
          sums[k] = sums[k]! + v;
        }
      }
    }
    return NutrientTotals(
      sums: Nutrients(
        calories: sums[NutrientKind.calories],
        proteinG: sums[NutrientKind.protein],
        carbsG: sums[NutrientKind.carbs],
        fatG: sums[NutrientKind.fat],
        fibreG: sums[NutrientKind.fibre],
      ),
      entryCount: count,
      missing: missing,
    );
  }

  final Nutrients sums;
  final int entryCount;
  final Map<NutrientKind, int> missing;

  double valueOf(NutrientKind kind) => sums.valueOf(kind) ?? 0;

  /// Entries that had no value for [kind].
  int missingOf(NutrientKind kind) => missing[kind] ?? 0;

  /// Nutrients that at least one entry did not record.
  List<NutrientKind> get incompleteKinds => [
    for (final k in NutrientKind.values)
      if (missingOf(k) > 0) k,
  ];
}
