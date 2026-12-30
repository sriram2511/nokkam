class GoalMilestone {
  const GoalMilestone({
    required this.id,
    required this.goalId,
    required this.title,
    required this.isCompleted,
    required this.sortOrder,
  });

  final int id;
  final int goalId;
  final String title;
  final bool isCompleted;
  final int sortOrder;
}

/// A long-term personal goal. Progress comes from [milestones] when there are
/// any, otherwise from [manualProgress].
class PersonalGoal {
  const PersonalGoal({
    required this.id,
    required this.title,
    this.description,
    this.targetDate,
    this.manualProgress = 0,
    this.milestones = const [],
    this.isArchived = false,
  });

  final int id;
  final String title;
  final String? description;

  /// Optional target, as a local date.
  final DateTime? targetDate;

  /// 0..100. Used only while there are no milestones.
  final int manualProgress;
  final List<GoalMilestone> milestones;
  final bool isArchived;

  bool get usesMilestones => milestones.isNotEmpty;
}
