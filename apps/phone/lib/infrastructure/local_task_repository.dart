import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../domain/task.dart';
import '../domain/task_repository.dart';

class SharedPreferencesTaskRepository implements TaskRepository {
  SharedPreferencesTaskRepository(this._preferences);

  static const storageKey = 'cnr.tasks.v1';

  final SharedPreferences _preferences;

  static Future<SharedPreferencesTaskRepository> create() async {
    return SharedPreferencesTaskRepository(
      await SharedPreferences.getInstance(),
    );
  }

  @override
  Future<List<Task>> loadTasks() async {
    final raw = _preferences.getString(storageKey);
    if (raw == null || raw.isEmpty) {
      return const [];
    }

    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List<Object?>) {
        throw const FormatException('Stored task data is not a list.');
      }

      return decoded
          .map(
            (item) => Task.fromJson(
              (item! as Map<Object?, Object?>).map(
                (key, value) => MapEntry(key! as String, value),
              ),
            ),
          )
          .toList(growable: false);
    } on FormatException {
      throw const TaskStorageException(
        'Stored tasks could not be read. Clear local app data and try again.',
      );
    } on TypeError {
      throw const TaskStorageException(
        'Stored tasks have an invalid shape. Clear local app data and try again.',
      );
    }
  }

  @override
  Future<void> saveTask(Task task) async {
    final tasks = await loadTasks();
    final nextTasks = [
      ...tasks.where((existing) => existing.id != task.id),
      task,
    ];
    final encoded = jsonEncode(
      nextTasks.map((item) => item.toJson()).toList(growable: false),
    );
    final saved = await _preferences.setString(storageKey, encoded);
    if (!saved) {
      throw const TaskStorageException('The task could not be saved locally.');
    }
  }

  @override
  Future<void> deleteTask(String taskId) async {
    final tasks = await loadTasks();
    final nextTasks = tasks.where((task) => task.id != taskId).toList();
    if (nextTasks.length == tasks.length) return;
    final saved = await _preferences.setString(
      storageKey,
      jsonEncode(nextTasks.map((item) => item.toJson()).toList()),
    );
    if (!saved) {
      throw const TaskStorageException(
        'The task could not be deleted locally.',
      );
    }
  }
}

class TaskStorageException implements Exception {
  const TaskStorageException(this.message);

  final String message;

  @override
  String toString() => message;
}
