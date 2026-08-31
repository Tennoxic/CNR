import 'models.dart';

/// Returns true when a task can no longer become the active task.
bool isTerminalTask(Task task) =>
    task.status == TaskStatus.completed ||
    task.status == TaskStatus.cancelled ||
    task.status == TaskStatus.archived;

/// Returns the ordered members of one queue.
List<Task> queueMembers(Iterable<Task> tasks, String queueId) {
  final members = tasks
      .where((task) => task.queueId == queueId)
      .toList(growable: false);
  members.sort((a, b) => a.queuePosition!.compareTo(b.queuePosition!));
  return members;
}

/// Finds the only task allowed to produce notifications for a queue.
///
/// A cancelled or archived task deliberately blocks the queue. Progress is
/// allowed only through an explicit completion, never by silently skipping a
/// task.
Task? activeQueueTask(Iterable<Task> tasks, String queueId, {DateTime? from}) {
  final now = from ?? DateTime.now();
  final members = queueMembers(tasks, queueId);
  for (final task in members) {
    if (task.status == TaskStatus.completed) continue;
    if (task.status == TaskStatus.cancelled ||
        task.status == TaskStatus.archived) {
      return null;
    }
    if (!_allPriorTasksCompleted(task, members)) return null;
    final availableAt = task.availableAt;
    if (availableAt != null && availableAt.isAfter(now)) return null;
    return task;
  }
  return null;
}

/// Returns whether [task] is the current queue head and can be acted on.
bool isQueueTaskActive(Task task, Iterable<Task> tasks, {DateTime? from}) {
  if (task.queueId == null) return !isTerminalTask(task);
  final active = activeQueueTask(tasks, task.queueId!, from: from);
  return active?.id == task.id;
}

/// Returns only tasks which the phone is allowed to schedule now.
///
/// Non-queue tasks keep their existing behavior. For each queue, at most one
/// task is returned.
List<Task> schedulableTasks(Iterable<Task> tasks, {DateTime? from}) {
  final values = tasks.toList(growable: false);
  final result = <Task>[];
  for (final task in values) {
    if (task.queueId == null && !isTerminalTask(task)) result.add(task);
  }

  final queueIds = values
      .map((task) => task.queueId)
      .whereType<String>()
      .toSet();
  for (final queueId in queueIds) {
    final active = activeQueueTask(values, queueId, from: from);
    if (active != null) result.add(active);
  }
  return result;
}

/// Finds the next incomplete member after [task].
Task? nextQueueTask(Task task, Iterable<Task> tasks) {
  final queueId = task.queueId;
  final position = task.queuePosition;
  if (queueId == null || position == null) return null;
  for (final candidate in queueMembers(tasks, queueId)) {
    if (candidate.queuePosition! > position &&
        candidate.status != TaskStatus.completed) {
      return candidate;
    }
  }
  return null;
}

/// Returns the next local calendar day's midnight.
DateTime nextLocalDayStart(DateTime now) =>
    DateTime(now.year, now.month, now.day + 1);

bool _allPriorTasksCompleted(Task task, List<Task> members) {
  final position = task.queuePosition;
  if (position == null) return false;
  for (
    var expectedPosition = 1;
    expectedPosition < position;
    expectedPosition++
  ) {
    Task? prior;
    for (final candidate in members) {
      if (candidate.queuePosition == expectedPosition) {
        prior = candidate;
        break;
      }
    }
    if (prior == null || prior.status != TaskStatus.completed) return false;
  }
  return true;
}
