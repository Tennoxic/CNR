import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'application/task_service.dart';
import 'infrastructure/android_notification_scheduler.dart';
import 'infrastructure/local_task_repository.dart';
import 'infrastructure/router_sync_client.dart';
import 'infrastructure/sync_store.dart';
import 'presentation/cnr_app.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final repository = await SharedPreferencesTaskRepository.create();
  final scheduler = AndroidNotificationScheduler();
  final timezone = await scheduler.deviceTimezone();
  final preferences = await SharedPreferences.getInstance();
  final syncStore = SyncStore(preferences);
  final syncClient = RouterSyncClient(
    store: syncStore,
    repository: repository,
    scheduler: scheduler,
  );
  final service = TaskService(
    repository: repository,
    scheduler: scheduler,
    timezone: timezone,
  );

  runApp(
    CnrApp(
      service: service,
      scheduler: scheduler,
      syncClient: syncClient,
      syncStore: syncStore,
    ),
  );
}
