import 'dart:async';

import 'package:flutter/material.dart';

import '../application/task_service.dart';
import '../domain/notification_scheduler.dart';
import '../domain/task.dart';
import '../infrastructure/router_sync_client.dart';
import '../infrastructure/sync_store.dart';
import 'task_card.dart';
import 'task_detail_page.dart';
import 'task_form_page.dart';
import 'router_connection_page.dart';
import 'router_status_indicator.dart';

class TaskHomePage extends StatefulWidget {
  const TaskHomePage({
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
  State<TaskHomePage> createState() => _TaskHomePageState();
}

class _TaskHomePageState extends State<TaskHomePage> {
  static const _routerHealthInterval = Duration(seconds: 30);

  final _scaffoldKey = GlobalKey<ScaffoldMessengerState>();
  StreamSubscription<NotificationInteraction>? _interactionSubscription;
  Timer? _retentionTimer;
  Timer? _routerHealthTimer;
  List<Task> _tasks = const [];
  NotificationInteraction? _pendingInteraction;
  bool _loading = true;
  bool _refreshing = false;
  bool _syncing = false;
  bool _routerHealthChecking = false;
  bool _routerHealthy = false;
  bool? _permissionGranted;
  String? _syncMessage;
  int _selectedTab = 0;

  @override
  void initState() {
    super.initState();
    _interactionSubscription = widget.scheduler.interactions.listen(
      _receiveInteraction,
      onError: (Object error, StackTrace stackTrace) {
        _showError(error);
      },
    );
    _retentionTimer = Timer.periodic(const Duration(hours: 1), (_) {
      if (!mounted || _refreshing || _syncing) return;
      unawaited(_loadTasks());
    });
    if (widget.syncClient != null && widget.syncStore != null) {
      _routerHealthTimer = Timer.periodic(_routerHealthInterval, (_) {
        unawaited(_checkRouterHealth());
      });
      unawaited(_checkRouterHealth());
    }
    unawaited(_loadTasks());
  }

  @override
  void dispose() {
    unawaited(_interactionSubscription?.cancel());
    _retentionTimer?.cancel();
    _routerHealthTimer?.cancel();
    super.dispose();
  }

  Future<void> _checkRouterHealth() async {
    if (!mounted || widget.syncClient == null || _routerHealthChecking) {
      return;
    }
    _routerHealthChecking = true;
    try {
      final healthy = await widget.syncClient!.ping();
      if (mounted) setState(() => _routerHealthy = healthy);
    } finally {
      _routerHealthChecking = false;
    }
  }

  Future<void> _loadTasks({bool showSpinner = false}) async {
    if (showSpinner && mounted) {
      setState(() => _refreshing = true);
    }

    try {
      await widget.service.purgeExpiredTasks();
      if (widget.syncClient != null) {
        if (mounted) setState(() => _syncing = true);
        final syncResult = await widget.syncClient!.sync();
        if (mounted) {
          setState(() {
            _syncing = false;
            _syncMessage = syncResult.message;
            _routerHealthy = syncResult.connected;
          });
        }
      }
      final tasks = await widget.service.loadTasks();
      await widget.service.rescheduleAll(tasks);
      final permissionGranted = await widget.scheduler.checkPermission();
      final initialInteraction = await widget.scheduler
          .readInitialInteraction();
      if (!mounted) return;

      setState(() {
        _tasks = _sortTasks(tasks);
        _permissionGranted = permissionGranted;
        _loading = false;
        _refreshing = false;
        _syncing = false;
      });

      final interaction = _pendingInteraction ?? initialInteraction;
      _pendingInteraction = null;
      if (interaction != null) {
        unawaited(_processInteraction(interaction));
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _refreshing = false;
        _syncing = false;
      });
      _showError(error);
    }
  }

  List<Task> _sortTasks(Iterable<Task> tasks) {
    final sorted = tasks
        .where((task) => task.status != TaskStatus.archived)
        .toList();
    sorted.sort((a, b) {
      final aAt = _nextReminder(a);
      final bAt = _nextReminder(b);
      if (aAt == null && bAt == null) return 0;
      if (aAt == null) return 1;
      if (bAt == null) return -1;
      return aAt.compareTo(bAt);
    });
    return sorted;
  }

  DateTime? _nextReminder(Task task) {
    return nextTaskOccurrence(task);
  }

  void _receiveInteraction(NotificationInteraction interaction) {
    if (_loading) {
      _pendingInteraction = interaction;
      return;
    }
    unawaited(_processInteraction(interaction));
  }

  Future<void> _processInteraction(NotificationInteraction interaction) async {
    final task = _tasks
        .where((item) => item.id == interaction.taskId)
        .firstOrNull;
    if (task == null) {
      _showError(
        'The notification refers to a task that is no longer available.',
      );
      return;
    }

    if (interaction.action == NotificationAction.open) {
      if (!mounted) return;
      final changed = await Navigator.of(context).push<bool>(
        MaterialPageRoute(
          builder: (_) => TaskDetailPage(
            service: widget.service,
            task: task,
            locked: task.queueId != null && !isQueueTaskActive(task, _tasks),
            onCompleted: _syncCompletion,
          ),
        ),
      );
      if (changed == true) {
        await _loadTasks();
      }
      return;
    }

    try {
      if (interaction.action == NotificationAction.complete) {
        await _completeTask(task);
      } else {
        await widget.service.snoozeTask(task);
        _showMessage('Task snoozed for 10 minutes.');
      }
      await _loadTasks();
    } catch (error) {
      _showError(error);
    }
  }

  Future<void> _requestPermission() async {
    try {
      final granted = await widget.scheduler.requestPermission();
      if (!mounted) return;
      setState(() => _permissionGranted = granted);
      if (!granted) {
        _showError(
          'Notifications are still disabled. Enable them in Android settings.',
        );
      }
    } catch (error) {
      _showError(error);
    }
  }

  Future<void> _openCreateTask() async {
    final created = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => TaskFormPage(service: widget.service)),
    );
    if (created == true) {
      await _loadTasks();
      _showMessage('Reminder scheduled locally on this phone.');
    }
  }

  Future<void> _complete(Task task) async {
    try {
      await _completeTask(task);
      await _loadTasks();
    } catch (error) {
      _showError(error);
    }
  }

  Future<void> _completeTask(Task task) async {
    final synced = await _completeLocallyAndSync(task);
    _showMessage(
      synced
          ? 'Task completed.'
          : 'Task completed locally; Router sync is pending.',
    );
  }

  Future<bool> _completeLocallyAndSync(Task task) async {
    await widget.service.completeTask(task);
    return _syncCompletion(task);
  }

  Future<bool> _syncCompletion(Task task) async {
    if (widget.syncClient == null) return true;
    try {
      return await widget.syncClient!.queueCompletion(task);
    } on Object {
      return false;
    }
  }

  Future<void> _snooze(Task task) async {
    try {
      await widget.service.snoozeTask(task);
      await _loadTasks();
      _showMessage('Task snoozed for 10 minutes.');
    } catch (error) {
      _showError(error);
    }
  }

  Future<void> _deleteTask(Task task) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete task?'),
        content: Text('Delete "${task.title}" from this phone?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await widget.service.deleteTask(task);
      await _loadTasks();
      _showMessage('Task deleted locally.');
    } catch (error) {
      _showError(error);
    }
  }

  Future<void> _openRouter() async {
    if (widget.syncClient == null || widget.syncStore == null) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => RouterConnectionPage(
          client: widget.syncClient!,
          store: widget.syncStore!,
        ),
      ),
    );
    await _loadTasks();
    await _checkRouterHealth();
  }

  void _showMessage(String message) {
    _scaffoldKey.currentState?.showSnackBar(SnackBar(content: Text(message)));
  }

  void _showError(Object error) {
    final message = error is TaskValidationException
        ? error.message
        : error is NotificationSchedulerException
        ? error.message
        : error.toString();
    _scaffoldKey.currentState?.showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    return ScaffoldMessenger(
      key: _scaffoldKey,
      child: Scaffold(
        appBar: AppBar(
          title: Text(_tabTitle),
          actions: [
            if (widget.syncClient != null && widget.syncStore != null)
              RouterStatusIndicator(connected: _routerHealthy),
            if (widget.syncClient != null && widget.syncStore != null)
              IconButton(
                tooltip: 'Router connection',
                onPressed: _openRouter,
                icon: const Icon(Icons.devices_outlined),
              ),
            IconButton(
              tooltip: 'Refresh local reminders',
              onPressed: _refreshing || _syncing
                  ? null
                  : () => _loadTasks(showSpinner: true),
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _selectedTab == 0
            ? RefreshIndicator(
                onRefresh: _loadTasks,
                child: _buildContent(context),
              )
            : _buildContent(context),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _selectedTab,
          onDestinationSelected: (index) {
            setState(() => _selectedTab = index);
          },
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.today_outlined),
              selectedIcon: Icon(Icons.today),
              label: 'Today',
            ),
            NavigationDestination(
              icon: Icon(Icons.check_circle_outline),
              selectedIcon: Icon(Icons.check_circle),
              label: 'Completed',
            ),
            NavigationDestination(
              icon: Icon(Icons.devices_outlined),
              selectedIcon: Icon(Icons.devices),
              label: 'Devices',
            ),
            NavigationDestination(
              icon: Icon(Icons.settings_outlined),
              selectedIcon: Icon(Icons.settings),
              label: 'Settings',
            ),
          ],
        ),
        floatingActionButton: _selectedTab == 0
            ? FloatingActionButton.extended(
                onPressed: _openCreateTask,
                icon: const Icon(Icons.add),
                label: const Text('Create task'),
              )
            : null,
      ),
    );
  }

  String get _tabTitle => switch (_selectedTab) {
    0 => 'Today',
    1 => 'Completed',
    2 => 'Devices',
    _ => 'Settings',
  };

  Widget _buildContent(BuildContext context) {
    if (_selectedTab == 1) return _buildCompletedContent(context);
    if (_selectedTab == 2) return _buildDevicesContent(context);
    if (_selectedTab == 3) return _buildSettingsContent(context);
    final todayTasks = _tasks
        .where(
          (task) =>
              task.status != TaskStatus.completed &&
              task.status != TaskStatus.cancelled,
        )
        .toList(growable: false);
    if (todayTasks.isEmpty) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 120),
        children: [
          _buildLocalModeCard(context),
          if (_permissionGranted == false) ...[
            const SizedBox(height: 12),
            _buildPermissionCard(context),
          ],
          const SizedBox(height: 56),
          const Icon(Icons.notifications_none, size: 56),
          const SizedBox(height: 16),
          Text(
            'No tasks yet',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 8),
          Text(
            'Create a reminder and it will run on this phone, even when the network is offline.',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ],
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 120),
      children: [
        _buildLocalModeCard(context),
        if (_permissionGranted == false) ...[
          const SizedBox(height: 12),
          _buildPermissionCard(context),
        ],
        const SizedBox(height: 20),
        Text(
          '${todayTasks.length} ${todayTasks.length == 1 ? 'task' : 'tasks'}',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        ...todayTasks.map(
          (task) => Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: TaskCard(
              task: task,
              locked: task.queueId != null && !isQueueTaskActive(task, _tasks),
              onTap: () async {
                final changed = await Navigator.of(context).push<bool>(
                  MaterialPageRoute(
                    builder: (_) => TaskDetailPage(
                      service: widget.service,
                      task: task,
                      locked:
                          task.queueId != null &&
                          !isQueueTaskActive(task, _tasks),
                      onCompleted: _syncCompletion,
                    ),
                  ),
                );
                if (changed == true) await _loadTasks();
              },
              onComplete:
                  task.status == TaskStatus.completed ||
                      (task.queueId != null && !isQueueTaskActive(task, _tasks))
                  ? null
                  : () => _complete(task),
              onSnooze:
                  task.status == TaskStatus.completed ||
                      (task.queueId != null && !isQueueTaskActive(task, _tasks))
                  ? null
                  : () => _snooze(task),
              onDelete: task.queueId != null && !isQueueTaskActive(task, _tasks)
                  ? null
                  : () => _deleteTask(task),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildCompletedContent(BuildContext context) {
    final completed = _tasks
        .where(
          (task) =>
              task.status == TaskStatus.completed ||
              task.status == TaskStatus.cancelled,
        )
        .toList(growable: false);
    if (completed.isEmpty) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(20, 32, 20, 120),
        children: [
          const Icon(Icons.check_circle_outline, size: 56),
          const SizedBox(height: 16),
          Text(
            'No completed tasks',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleLarge,
          ),
        ],
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: [
        Text(
          '${completed.length} completed task${completed.length == 1 ? '' : 's'}',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 4),
        Text(
          'Completed and cancelled tasks are kept locally for 3 days.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 8),
        ...completed.map(
          (task) => Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: TaskCard(
              task: task,
              onTap: () async {
                await Navigator.of(context).push<bool>(
                  MaterialPageRoute(
                    builder: (_) =>
                        TaskDetailPage(service: widget.service, task: task),
                  ),
                );
                await _loadTasks();
              },
              onComplete: null,
              onSnooze: null,
              onDelete: () => _deleteTask(task),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildDevicesContent(BuildContext context) {
    final connection = widget.syncStore?.loadConnection();
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
      children: [
        Card.filled(
          child: ListTile(
            leading: Icon(
              connection == null
                  ? Icons.devices_other_outlined
                  : Icons.devices_other,
            ),
            title: Text(
              connection == null ? 'No Router paired' : connection.name,
            ),
            subtitle: Text(
              connection == null
                  ? 'Local reminders continue without a Router.'
                  : 'Direct local connection · tasks are imported locally',
            ),
          ),
        ),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: widget.syncClient == null ? null : _openRouter,
          icon: const Icon(Icons.link),
          label: Text(connection == null ? 'Pair Router' : 'Manage Router'),
        ),
        if (_syncMessage != null) ...[
          const SizedBox(height: 16),
          Text(_syncMessage!),
        ],
      ],
    );
  }

  Widget _buildSettingsContent(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
      children: [
        Card.outlined(
          child: Column(
            children: [
              ListTile(
                leading: const Icon(Icons.notifications_outlined),
                title: const Text('Notification permission'),
                subtitle: Text(
                  _permissionGranted == true ? 'Granted' : 'Required',
                ),
                trailing: _permissionGranted == true
                    ? const Icon(Icons.check_circle, color: Colors.green)
                    : TextButton(
                        onPressed: _requestPermission,
                        child: const Text('Allow'),
                      ),
              ),
              const Divider(height: 1),
              const ListTile(
                leading: Icon(Icons.offline_bolt_outlined),
                title: Text('Offline-first reminders'),
                subtitle: Text(
                  'Scheduled reminders run locally without a network connection.',
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        if (widget.syncClient != null)
          OutlinedButton.icon(
            onPressed: _openRouter,
            icon: const Icon(Icons.devices_outlined),
            label: const Text('Open Router connection'),
          ),
      ],
    );
  }

  Widget _buildLocalModeCard(BuildContext context) {
    final connection = widget.syncStore?.loadConnection();
    final title = connection == null ? 'Local-first mode' : 'Router connected';
    final subtitle =
        _syncMessage ??
        (connection == null
            ? 'Reminders run on this phone; pair a desktop Router when ready.'
            : 'Router tasks are imported once; all reminder state stays on this phone.');
    return Card.filled(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              Icons.offline_bolt_outlined,
              color: Theme.of(context).colorScheme.primary,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [Text(title), SizedBox(height: 4), Text(subtitle)],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPermissionCard(BuildContext context) {
    return Card(
      color: Theme.of(context).colorScheme.errorContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
        child: Row(
          children: [
            Icon(
              Icons.notifications_off_outlined,
              color: Theme.of(context).colorScheme.onErrorContainer,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'Notification permission is required for reminders.',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onErrorContainer,
                ),
              ),
            ),
            TextButton(
              onPressed: _requestPermission,
              child: const Text('Allow'),
            ),
          ],
        ),
      ),
    );
  }
}
