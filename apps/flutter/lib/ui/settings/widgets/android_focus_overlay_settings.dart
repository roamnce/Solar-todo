import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shadcn_ui/shadcn_ui.dart' show ShadSwitch;
import 'package:pomodoist/config/android_focus_timer_dependencies.dart';
import 'package:pomodoist/ui/core/localization/app_l10n.dart';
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
  bool _enabled = false;
  bool _permission = false;
  bool _loading = true;

  AndroidFocusTimerController get _controller =>
      ref.read(androidFocusTimerProvider);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_refreshPermission());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_refreshPermission());
  }

  Future<void> _refreshPermission() async {
    final permission = await _controller.canDrawOverlays();
    if (!mounted) return;
    setState(() {
      _permission = permission;
      _enabled = _controller.overlayEnabled;
      _loading = false;
    });
  }

  Future<void> _toggle(bool value) async {
    if (_loading) return;
    if (value && !_permission) {
      await _controller.openOverlaySettings();
      return;
    }
    await saveSetting(context, _controller.setOverlayEnabled(value));
    if (!mounted) return;
    setState(() => _enabled = value);
  }

  @override
  Widget build(BuildContext context) {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return const SizedBox.shrink();
    }
    final l10n = context.l10n;
    return SettingsRow(
      title: l10n.settingsAndroidOverlayTitle,
      subtitle: _permission
          ? l10n.settingsAndroidOverlaySubtitle
          : l10n.settingsAndroidOverlayPermission,
      controlWidth: 48,
      control: ShadSwitch(
        value: _enabled && _permission,
        onChanged: _loading ? null : _toggle,
      ),
      onTap: _permission
          ? null
          : () => unawaited(_controller.openOverlaySettings()),
    );
  }
}
