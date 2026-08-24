import 'package:flutter/material.dart';

import '../application/task_service.dart';
import '../domain/notification_scheduler.dart';
import '../infrastructure/router_sync_client.dart';
import '../infrastructure/sync_store.dart';
import 'task_form_page.dart';
import 'task_home_page.dart';

class CnrApp extends StatelessWidget {
  const CnrApp({
    required this.service,
    required this.scheduler,
    this.syncClient,
    this.syncStore,
    super.key,
  });

  final TaskService service;
  final NotificationScheduler scheduler;
  final RouterSyncClient? syncClient;
  final SyncStore? syncStore;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'CNR',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF3559A8),
          brightness: Brightness.light,
        ),
        useMaterial3: true,
      ),
      home: TaskHomePage(
        service: service,
        scheduler: scheduler,
        syncClient: syncClient,
        syncStore: syncStore,
      ),
      onGenerateRoute: (settings) {
        if (settings.name == '/create') {
          return MaterialPageRoute<void>(
            builder: (_) => TaskFormPage(service: service),
            settings: settings,
          );
        }
        return null;
      },
    );
  }
}
