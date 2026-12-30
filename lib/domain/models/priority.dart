enum PriorityCategory {
  work('Work'),
  health('Health'),
  learning('Learning'),
  personal('Personal'),
  other('Other');

  const PriorityCategory(this.label);
  final String label;

  static PriorityCategory fromName(String name) => PriorityCategory.values
      .firstWhere((c) => c.name == name, orElse: () => PriorityCategory.other);
}

/// How important a priority is. Higher [weight] sorts first.
enum PriorityLevel {
  low('Low', 0),
  medium('Medium', 1),
  high('High', 2);

  const PriorityLevel(this.label, this.weight);
  final String label;
  final int weight;

  static PriorityLevel fromName(String? name) => PriorityLevel.values
      .firstWhere((l) => l.name == name, orElse: () => PriorityLevel.medium);
}

class Priority {
  const Priority({
    required this.id,
    required this.title,
    required this.category,
    required this.isCompleted,
    required this.date,
    this.description,
    this.level = PriorityLevel.medium,
    this.dueDate,
  });

  final int id;
  final String title;
  final String? description;
  final PriorityCategory category;
  final PriorityLevel level;
  final bool isCompleted;

  /// The local day this priority is planned for. It never moves by itself.
  final DateTime date;

  /// Optional deadline, as a local date.
  final DateTime? dueDate;
}
