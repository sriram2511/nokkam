import 'package:flutter_test/flutter_test.dart';
import 'package:nokkam/core/utils/date_utils.dart';
import 'package:nokkam/domain/models/health_metric.dart';
import 'package:nokkam/domain/models/nutrition.dart';
import 'package:nokkam/domain/services/weight_validator.dart';

void main() {
  group('WeightValidator', () {
    test('rejects empty and non-numeric input', () {
      expect(WeightValidator.validateValue('', WeightUnit.kg), isNotNull);
      expect(WeightValidator.validateValue('abc', WeightUnit.kg), isNotNull);
    });

    test('rejects values outside the plausible range per unit', () {
      expect(WeightValidator.validateValue('0', WeightUnit.kg), isNotNull);
      expect(WeightValidator.validateValue('-5', WeightUnit.kg), isNotNull);
      expect(WeightValidator.validateValue('500', WeightUnit.kg), isNotNull);
      expect(WeightValidator.validateValue('100', WeightUnit.lb), isNull);
      expect(WeightValidator.validateValue('30', WeightUnit.lb), isNotNull);
    });

    test('accepts valid values including a decimal comma', () {
      expect(WeightValidator.validateValue('72.4', WeightUnit.kg), isNull);
      expect(WeightValidator.validateValue('72,4', WeightUnit.kg), isNull);
      expect(WeightValidator.parse('72,4'), 72.4);
    });

    test('rejects future dates but accepts today', () {
      final now = DateTime(2025, 1, 15, 9);
      expect(WeightValidator.validateDate(DateTime(2025, 1, 15), now), isNull);
      expect(WeightValidator.validateDate(DateTime(2025, 1, 14), now), isNull);
      expect(
        WeightValidator.validateDate(DateTime(2025, 1, 16), now),
        isNotNull,
      );
    });
  });

  group('NutritionDailySummary', () {
    test('reports no meals and no remaining value without data', () {
      const s = NutritionDailySummary.empty();
      expect(s.hasMeals, isFalse);
      expect(s.hasTarget, isFalse);
      expect(s.remainingCalories, isNull);
      expect(s.calorieFraction, isNull);
    });

    test('computes remaining and fraction against a target', () {
      const s = NutritionDailySummary(
        mealCount: 2,
        calories: 1500,
        proteinG: 80,
        carbsG: 150,
        fatG: 50,
        fibreG: 20,
        targetCalories: 2000,
      );
      expect(s.remainingCalories, 500);
      expect(s.calorieFraction, 0.75);
    });

    test('clamps the fraction and reports a negative remainder when over', () {
      const s = NutritionDailySummary(
        mealCount: 1,
        calories: 2500,
        proteinG: 0,
        carbsG: 0,
        fatG: 0,
        fibreG: 0,
        targetCalories: 2000,
      );
      expect(s.remainingCalories, -500);
      expect(s.calorieFraction, 1.0);
    });

    test('treats a zero target as not set', () {
      const s = NutritionDailySummary.empty(targetCalories: 0);
      expect(s.hasTarget, isFalse);
    });
  });

  group('date utils', () {
    test('dayKey uses the local calendar day, zero padded', () {
      expect(dayKey(DateTime(2025, 3, 7, 23, 59)), '2025-03-07');
      expect(dayKey(DateTime(2025, 12, 31)), '2025-12-31');
    });

    test('greeting follows the local hour', () {
      String at(int h) => Greeting.forTime(DateTime(2025, 1, 1, h)).title;
      expect(at(5), 'Good morning.');
      expect(at(11), 'Good morning.');
      expect(at(12), 'Good afternoon.');
      expect(at(17), 'Good evening.');
      expect(at(22), 'Good night.');
      expect(at(3), 'Good night.');
    });

    test('formats dates, durations and numbers', () {
      expect(formatLongDate(DateTime(2025, 12, 22)), 'Monday, 22 December');
      expect(formatDuration(const Duration(minutes: 5)), '5m');
      expect(formatDuration(const Duration(minutes: 125)), '2h 05m');
      expect(formatInt(12345), '12,345');
      expect(formatInt(999), '999');
      expect(trimDecimal(72.0), '72');
      expect(trimDecimal(72.46), '72.5');
    });

    test('relative day labels', () {
      final now = DateTime(2025, 1, 15, 9);
      expect(relativeDayLabel(DateTime(2025, 1, 15, 1), now), 'Today');
      expect(relativeDayLabel(DateTime(2025, 1, 14, 23), now), 'Yesterday');
      expect(relativeDayLabel(DateTime(2025, 1, 10), now), '10 Jan');
    });
  });
}
