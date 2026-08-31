import 'package:cnr_phone/infrastructure/sync_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('persists and de-duplicates pending completions', () async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    final store = SyncStore(preferences);
    const completion = PendingTaskCompletion(
      taskId: 'task_1',
      operationId: 'complete_task_1_v1',
      expectedVersion: 1,
    );

    await store.enqueueCompletion(completion);
    await store.enqueueCompletion(completion);

    expect(store.loadPendingCompletions(), [completion]);
    expect(store.hasPendingCompletion('complete_task_1_v1'), isTrue);

    await store.removeCompletion(completion.operationId);

    expect(store.loadPendingCompletions(), isEmpty);
  });
}
