import 'package:flutter/services.dart';

class AndroidFocusTimerSnapshot {
  const AndroidFocusTimerSnapshot({
    required this.runId,
    required this.taskId,
    required this.taskTitle,
    required this.phase,
    required this.targetEndAt,
    required this.paused,
    required this.remainingSeconds,
    required this.cycle,
    this.plannedSeconds = 0,
    this.style = 'radial',
    this.overlayEnabled = false,
  });

  final String runId;
  final String? taskId;
  final String? taskTitle;
  final String phase;
  final DateTime? targetEndAt;
  final bool paused;
  final int remainingSeconds;
  final int cycle;
  final int plannedSeconds;
  final String style;
  final bool overlayEnabled;

  Map<String, Object?> toMap() => {
    'runId': runId,
    'taskId': taskId,
    'taskTitle': taskTitle,
    'phase': phase,
    'targetEndAt': targetEndAt?.toUtc().millisecondsSinceEpoch,
    'paused': paused,
    'remainingSeconds': remainingSeconds,
    'plannedSeconds': plannedSeconds,
    'cycle': cycle,
    'style': style,
    'overlayEnabled': overlayEnabled,
  };
}

class AndroidFocusTimerBridge {
  AndroidFocusTimerBridge({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel('pomodoist/android_focus');

  final MethodChannel _channel;
  Future<void> Function(String action)? _onAction;
  bool _initialized = false;

  Future<void> initialize(Future<void> Function(String action) onAction) async {
    if (_initialized) return;
    _initialized = true;
    _onAction = onAction;
    _channel.setMethodCallHandler(_handleMethodCall);
    try {
      final action = await _channel.invokeMethod<String>(
        'consumePendingAction',
      );
      if (action != null) await _handleAction(action);
    } on MissingPluginException {
      // The bridge is only active on Android builds with the native host.
    } on PlatformException {
      // Native recovery is advisory and must not block the Focus UI.
    }
  }

  Future<void> sync(AndroidFocusTimerSnapshot snapshot) async {
    if (!_initialized) return;
    try {
      await _channel.invokeMethod<void>('sync', snapshot.toMap());
    } on MissingPluginException {
      // The bridge is only active on Android builds with the native host.
    } on PlatformException {
      // Native notification delivery is advisory after local state commits.
    }
  }

  Future<void> clear() async {
    if (!_initialized) return;
    try {
      await _channel.invokeMethod<void>('clear');
    } on MissingPluginException {
      // The bridge is only active on Android builds with the native host.
    } on PlatformException {
      // Native notification delivery is advisory after local state commits.
    }
  }

  Future<bool> canDrawOverlays() async {
    if (!_initialized) return false;
    try {
      return await _channel.invokeMethod<bool>('canDrawOverlays') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<void> openOverlaySettings() async {
    if (!_initialized) return;
    await _channel.invokeMethod<void>('openOverlaySettings');
  }

  void dispose() {
    if (!_initialized) return;
    _channel.setMethodCallHandler(null);
    _onAction = null;
    _initialized = false;
  }

  Future<Object?> _handleMethodCall(MethodCall call) async {
    if (call.method != 'focusAction' || call.arguments is! String) {
      throw MissingPluginException('Unsupported Android Focus method');
    }
    await _handleAction(call.arguments as String);
    return null;
  }

  Future<void> _handleAction(String action) async {
    final onAction = _onAction;
    if (onAction == null) return;
    await onAction(action);
    try {
      await _channel.invokeMethod<void>('ackPendingAction', action);
    } on MissingPluginException {
      // The pending action remains available for the next engine startup.
    } on PlatformException {
      // The pending action remains available for the next engine startup.
    }
  }
}
