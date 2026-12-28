import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pomodoist/data/services/platform/android_focus_timer_bridge.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('pomodoist/test_android_focus');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('serializes the authoritative timer snapshot', () {
    final snapshot = AndroidFocusTimerSnapshot(
      runId: 'run-1',
      taskId: 'task-1',
      taskTitle: 'Write tests',
      phase: 'work',
      targetEndAt: DateTime.utc(2026, 12, 28, 12, 30),
      paused: false,
      remainingSeconds: 900,
      cycle: 2,
    );

    expect(snapshot.toMap(), {
      'runId': 'run-1',
      'taskId': 'task-1',
      'taskTitle': 'Write tests',
      'phase': 'work',
      'targetEndAt': DateTime.utc(2026, 12, 28, 12, 30).millisecondsSinceEpoch,
      'paused': false,
      'remainingSeconds': 900,
      'plannedSeconds': 0,
      'cycle': 2,
      'style': 'radial',
      'overlayEnabled': false,
    });
  });

  test('consumes and acknowledges a pending native action', () async {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return call.method == 'consumePendingAction' ? 'pause' : null;
    });
    final actions = <String>[];
    final bridge = AndroidFocusTimerBridge(channel: channel);

    await bridge.initialize((action) async => actions.add(action));
    bridge.dispose();

    expect(actions, ['pause']);
    expect(calls.map((call) => call.method), [
      'consumePendingAction',
      'ackPendingAction',
    ]);
    expect(calls[1].arguments, 'pause');
  });

  test('sends sync snapshots through the native channel', () async {
    MethodCall? sync;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'sync') sync = call;
      return null;
    });
    final bridge = AndroidFocusTimerBridge(channel: channel);
    await bridge.initialize((_) async {});
    await bridge.sync(
      const AndroidFocusTimerSnapshot(
        runId: 'run-1',
        taskId: null,
        taskTitle: null,
        phase: 'shortBreak',
        targetEndAt: null,
        paused: true,
        remainingSeconds: 120,
        cycle: 3,
      ),
    );
    bridge.dispose();

    expect(sync?.arguments, {
      'runId': 'run-1',
      'taskId': null,
      'taskTitle': null,
      'phase': 'shortBreak',
      'targetEndAt': null,
      'paused': true,
      'remainingSeconds': 120,
      'plannedSeconds': 0,
      'cycle': 3,
      'style': 'radial',
      'overlayEnabled': false,
    });
  });

  test('reads overlay capability and opens overlay settings', () async {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return call.method == 'canDrawOverlays' ? true : null;
    });
    final bridge = AndroidFocusTimerBridge(channel: channel);
    await bridge.initialize((_) async {});

    expect(await bridge.canDrawOverlays(), isTrue);
    await bridge.openOverlaySettings();
    bridge.dispose();

    expect(calls.map((call) => call.method), [
      'consumePendingAction',
      'canDrawOverlays',
      'openOverlaySettings',
    ]);
  });
}
