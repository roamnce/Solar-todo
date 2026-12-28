import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shadcn_ui/shadcn_ui.dart' show ShadSwitch;
import 'package:pomodoist/ui/core/localization/app_l10n.dart';
import 'package:pomodoist/ui/settings/view_models/android_focus_overlay_view_model.dart';
import 'package:pomodoist/ui/settings/widgets/settings_components.dart';

class AndroidFocusOverlaySettings extends ConsumerStatefulWidget {
  const AndroidFocusOverlaySettings({super.key});

  @override
  ConsumerState<AndroidFocusOverlaySettings> createState() =>
      _AndroidFocusOverlaySettingsState();
}

class _AndroidFocusOverlaySettingsState
    extends ConsumerState<AndroidFocusOverlaySettings>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(
        ref.read(androidFocusOverlayViewModelProvider.notifier).refresh(),
      );
    }
  }

  Future<void> _toggle(bool value) async {
    final state = ref.read(androidFocusOverlayViewModelProvider);
    final viewModel = ref.read(androidFocusOverlayViewModelProvider.notifier);
    if (state.loading) return;
    if (value && !state.permission) {
      await viewModel.openPermissionSettings();
      return;
    }
    await saveSetting(context, viewModel.setEnabled(value));
  }

  @override
  Widget build(BuildContext context) {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return const SizedBox.shrink();
    }
    final l10n = context.l10n;
    final state = ref.watch(androidFocusOverlayViewModelProvider);
    final viewModel = ref.read(androidFocusOverlayViewModelProvider.notifier);
    return SettingsRow(
      title: l10n.settingsAndroidOverlayTitle,
      subtitle: state.permission
          ? l10n.settingsAndroidOverlaySubtitle
          : l10n.settingsAndroidOverlayPermission,
      controlWidth: 48,
      control: ShadSwitch(
        value: state.enabled && state.permission,
        onChanged: state.loading ? null : _toggle,
      ),
      onTap: state.permission
          ? null
          : () => unawaited(viewModel.openPermissionSettings()),
    );
  }
}
