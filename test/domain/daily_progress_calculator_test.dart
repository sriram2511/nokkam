import 'package:flutter_test/flutter_test.dart';
import 'package:nokkam/domain/models/habit.dart';
import 'package:nokkam/domain/models/priority.dart';
import 'package:nokkam/domain/services/daily_progress_calculator.dart';

HabitEntry habit(int id, {required bool done}) => HabitEntry(
  habit: Habit(id: id, name: 'Habit $id'),
  completed: done,
);

Priority priority(int id, {required bool done}) => Priority(
  id: id,
  title: 'Priority $id',
  category: PriorityCategory.work,
  isCompleted: done,
  date: DateTime(2025, 1, 15),
);

void main() {
  const calculator = EqualWeightProgressCalculator();

  test('is empty when nothing is configured, with no divide-by-zero', () {
    final p = calculator.calculate(habits: [], priorities: []);
    expect(p.isEmpty, isTrue);
    expect(p.total, 0);
    expect(p.fraction, 0);
    expect(p.percent, 0);
  });

  test('counts habits and priorities together', () {
    final p = calculator.calculate(
      habits: [
        habit(1, done: true),
        habit(2, done: true),
        habit(3, done: false),
      ],
      priorities: [priority(1, done: true), priority(2, done: false)],
    );
    expect(p.completed, 3);
    expect(p.total, 5);
    expect(p.habitsCompleted, 2);
    expect(p.habitsTotal, 3);
    expect(p.prioritiesCompleted, 1);
    expect(p.prioritiesTotal, 2);
    expect(p.percent, 60);
    expect(p.isEmpty, isFalse);
  });

  test('works with habits only', () {
    final p = calculator.calculate(
      habits: [habit(1, done: true), habit(2, done: false)],
      priorities: [],
    );
    expect(p.total, 2);
    expect(p.percent, 50);
  });

  test('works with priorities only', () {
    final p = calculator.calculate(
      habits: [],
      priorities: [priority(1, done: true)],
    );
    expect(p.percent, 100);
  });

  test('rounds to the nearest whole percent', () {
    // 4 of 6 = 66.67 -> 67
    final p = calculator.calculate(
      habits: [habit(1, done: true), habit(2, done: true)],
      priorities: [
        priority(1, done: true),
        priority(2, done: true),
        priority(3, done: false),
        priority(4, done: false),
      ],
    );
    expect(p.completed, 4);
    expect(p.total, 6);
    expect(p.percent, 67);
  });

  test('reaches 0% and 100% at the extremes', () {
    final none = calculator.calculate(
      habits: [habit(1, done: false)],
      priorities: [priority(1, done: false)],
    );
    final all = calculator.calculate(
      habits: [habit(1, done: true)],
      priorities: [priority(1, done: true)],
    );
    expect(none.percent, 0);
    expect(all.percent, 100);
  });
}
