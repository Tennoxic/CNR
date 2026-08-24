import 'task.dart';

abstract interface class TaskRepository {
  Future<List<Task>> loadTasks();

  Future<void> saveTask(Task task);

  Future<void> deleteTask(String taskId);
}

class InMemoryTaskRepository implements TaskRepository {
  InMemoryTaskRepository([Iterable<Task> initialTasks = const []])
    : _tasks = {for (final task in initialTasks) task.id: task};

  final Map<String, Task> _tasks;

  @override
  Future<List<Task>> loadTasks() async => _tasks.values.toList(growable: false);

  @override
  Future<void> saveTask(Task task) async {
    _tasks[task.id] = task;
  }

  @override
  Future<void> deleteTask(String taskId) async {
    _tasks.remove(taskId);
  }
}
