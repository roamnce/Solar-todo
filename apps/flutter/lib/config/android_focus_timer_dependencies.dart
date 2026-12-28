import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pomodoist/config/focus_dependencies.dart';
import 'package:pomodoist/config/providers.dart';
import 'package:pomodoist/data/services/platform/android_focus_timer_bridge.dart';
import 'package:pomodoist/domain/models/focus/focus_models.dart';

final androidFocusTimerProvider = Provider<AndroidFocusTimerController>((ref) {
  final controller = AndroidFocusTimerController(ref);
  ref.onDispose(controller.dispose);
  return controller;
});

final androidFocusTimerRuntimeProvider = Provider<void>((ref) {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
  final controller = ref.watch(androidFocusTimerProvider);
  ref.listen(
    activeFocusRunProvider,
    (_, _) => unawaited(controller.sync()),
    fireImmediately: true,
  );
  ref.listen(
    activeFocusIntervalProvider,
    (_, _) => unawaited(controller.sync()),
    fireImmediately: true,
  );
  ref.listen(
    focusTimerVisualStyleProvider,
    (_, _) => unawaited(controller.sync()),
  );
});

class AndroidFocusTimerController {
  AndroidFocusTimerController(this._ref);

  final Ref _ref;
  final AndroidFocusTimerBridge _bridge = AndroidFocusTimerBridge();
  Future<void>? _ready;
  Future<void> _syncChain = Future<void>.value();
  bool _disposed = false;
  static const _overlayPreferenceKey = 'focus.androidOverlayEnabled';

  Future<void> sync() {
    final next = _syncChain.then((_) => _syncCurrent());
    final settled = next.catchError((Object _) {});
    _syncChain = settled;
    return settled;
  }

  Future<void> _syncCurrent() async {
    if (_disposed) return;
    await (_ready ??= _initialize());
    if (_disposed) return;
    final run = _ref.read(activeFocusRunProvider).value;
    final interval = _ref.read(activeFocusIntervalProvider).value;
    if (run == null || interval == null || run.id != interval.runId) {
      await _bridge.clear();
      return;
    }

    final task = run.taskId == null
        ? null
        : _ref.read(taskProvider(run.taskId!)).value;
    final remaining = _ref.read(activeFocusRemainingProvider);
    final remainingSeconds = (remaining?.inSeconds ?? interval.plannedSeconds)
        .clamp(0, 1 << 31)
        .toInt();
    final style = _ref.read(focusTimerVisualStyleProvider).storageValue == 'bar'
        ? 'capsule'
        : 'radial';
    final targetEndAt = interval.status == 'running'
        ? interval.startedAt.toUtc().add(
            Duration(
              seconds: interval.plannedSeconds + interval.pausedTotalSeconds,
            ),
          )
        : null;
    await _bridge.sync(
      AndroidFocusTimerSnapshot(
        runId: run.id,
        taskId: run.taskId,
        taskTitle: task?.content,
        phase: interval.type,
        targetEndAt: targetEndAt,
        paused: interval.status == 'paused',
        remainingSeconds: remainingSeconds,
        cycle: interval.sequenceNumber,
        plannedSeconds: interval.plannedSeconds,
        style: style,
        overlayEnabled: _overlayEnabled,
      ),
    );
  }

  bool _overlayEnabled = false;

  bool get overlayEnabled => _overlayEnabled;

  Future<bool> canDrawOverlays() async {
    await (_ready ??= _initialize());
    return _bridge.canDrawOverlays();
  }

  Future<void> openOverlaySettings() async {
    await (_ready ??= _initialize());
    await _bridge.openOverlaySettings();
  }

  Future<void> setOverlayEnabled(bool enabled) async {
    _overlayEnabled = enabled && await canDrawOverlays();
    final preferences = await _ref.read(sharedPreferencesProvider.future);
    await preferences?.setBool(_overlayPreferenceKey, _overlayEnabled);
    await sync();
  }

  Future<void> _initialize() async {
    await _bridge.initialize(_handleAction);
    final preferences = await _ref.read(sharedPreferencesProvider.future);
    _overlayEnabled = preferences?.getBool(_overlayPreferenceKey) ?? false;
  }

  Future<void> _handleAction(String action) async {
    final repository = _ref.read(focusRepositoryProvider);
    switch (action) {
      case 'pause':
        (await repository.pauseActiveInterval()).getOrThrow();
        return;
      case 'resume':
        (await repository.resumeActiveInterval()).getOrThrow();
        return;
      case 'stop':
        (await repository.stopActiveRun(reason: StopFocusReason.stopped))
            .getOrThrow();
        return;
      case 'open':
        return;
    }
  }

  void dispose() {
    _disposed = true;
    _bridge.dispose();
  }
}
