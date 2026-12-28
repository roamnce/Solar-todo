import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pomodoist/config/android_focus_timer_dependencies.dart';

final androidFocusOverlayViewModelProvider =
    NotifierProvider.autoDispose<
      AndroidFocusOverlayViewModel,
      AndroidFocusOverlayState
    >(AndroidFocusOverlayViewModel.new);

final class AndroidFocusOverlayState {
  const AndroidFocusOverlayState({
    this.enabled = false,
    this.permission = false,
    this.loading = true,
  });

  final bool enabled;
  final bool permission;
  final bool loading;

  AndroidFocusOverlayState copyWith({
    bool? enabled,
    bool? permission,
    bool? loading,
  }) => AndroidFocusOverlayState(
    enabled: enabled ?? this.enabled,
    permission: permission ?? this.permission,
    loading: loading ?? this.loading,
  );
}

class AndroidFocusOverlayViewModel extends Notifier<AndroidFocusOverlayState> {
  late AndroidFocusTimerController _controller;

  @override
  AndroidFocusOverlayState build() {
    _controller = ref.watch(androidFocusTimerProvider);
    Future.microtask(refresh);
    return const AndroidFocusOverlayState();
  }

  Future<void> refresh() async {
    final permission = await _controller.canDrawOverlays();
    if (!ref.mounted) return;
    state = state.copyWith(
      enabled: _controller.overlayEnabled,
      permission: permission,
      loading: false,
    );
  }

  Future<void> openPermissionSettings() => _controller.openOverlaySettings();

  Future<void> setEnabled(bool enabled) async {
    if (state.loading) return;
    state = state.copyWith(loading: true);
    await _controller.setOverlayEnabled(enabled);
    await refresh();
  }
}
