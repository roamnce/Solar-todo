import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter/services.dart';
import 'package:shadcn_ui/shadcn_ui.dart' show LucideIcons;

import 'package:pomodoist/ui/core/localization/app_l10n.dart';
import 'package:pomodoist/ui/core/themes/app_motion.dart';
import 'package:pomodoist/ui/core/themes/app_theme.dart';

int _activeCompactTimeWheelDialogs = 0;

bool get isCompactTimeWheelDialogOpen => _activeCompactTimeWheelDialogs > 0;

String compactTimeLabel(BuildContext context) =>
    switch (Localizations.localeOf(context).languageCode) {
      'zh' => '时间',
      'en' => 'Time',
      _ => context.l10n.quickAddChangeTime,
    };

String compactTimeText(TimeOfDay time) =>
    '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';

Future<TimeOfDay?> showCompactTimeWheelDialog(
  BuildContext context, {
  required TimeOfDay initialTime,
}) {
  final navigator = Navigator.of(context, rootNavigator: true);
  final route = DialogRoute<TimeOfDay>(
    context: context,
    requestFocus: true,
    builder: (context) {
      final dialog = _TimeWheelDialog(initialTime: initialTime);
      if (Router.maybeOf(context) == null) return dialog;
      return BackButtonListener(
        onBackButtonPressed: () async {
          if (ModalRoute.of(context)?.isCurrent != true) return false;
          Navigator.of(context).pop();
          return true;
        },
        child: dialog,
      );
    },
  );
  _activeCompactTimeWheelDialogs++;
  try {
    final result = navigator.push(route);
    // Keep the route and its barrier above Quick Add's manual overlay.
    navigator.overlay!.rearrange(
      route.overlayEntries,
      below: route.overlayEntries.first,
    );
    return result.whenComplete(() {
      _activeCompactTimeWheelDialogs--;
    });
  } catch (_) {
    _activeCompactTimeWheelDialogs--;
    rethrow;
  }
}

class _TimeWheelDialog extends StatefulWidget {
  const _TimeWheelDialog({required this.initialTime});

  final TimeOfDay initialTime;

  @override
  State<_TimeWheelDialog> createState() => _TimeWheelDialogState();
}

class _TimeWheelDialogState extends State<_TimeWheelDialog> {
  late TimeOfDay _time = widget.initialTime;
  late final _hours = FixedExtentScrollController(initialItem: _time.hour);
  late final _minutes = FixedExtentScrollController(initialItem: _time.minute);
  final _hourFocus = FocusNode();
  final _minuteFocus = FocusNode();
  int? _pendingHour;
  int? _pendingMinute;
  final _input = TextEditingController();
  bool _typing = false;

  @override
  void dispose() {
    _hours.dispose();
    _minutes.dispose();
    _hourFocus.dispose();
    _minuteFocus.dispose();
    _input.dispose();
    super.dispose();
  }

  TimeOfDay? get _value {
    if (!_typing) return _time;
    final match = RegExp(r'^([01]\d|2[0-3]):([0-5]\d)$').firstMatch(_input.text);
    if (match == null) return null;
    return TimeOfDay(hour: int.parse(match[1]!), minute: int.parse(match[2]!));
  }

  void _toggleInput() {
    if (!_typing) {
      final text = compactTimeText(_time);
      _input.value = TextEditingValue(
        text: text,
        selection: TextSelection(baseOffset: 0, extentOffset: text.length),
      );
    } else {
      _time = _value ?? _time;
      _pendingHour = null;
      _pendingMinute = null;
      if (_hours.hasClients) _hours.jumpToItem(_time.hour);
      if (_minutes.hasClients) _minutes.jumpToItem(_time.minute);
    }
    setState(() => _typing = !_typing);
  }

  void _confirm() {
    final value = _value;
    if (value != null) Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final l10n = context.l10n;
    final material = MaterialLocalizations.of(context);
    return Dialog(
      key: const Key('quick-add-time-dialog'),
      constraints: const BoxConstraints(maxWidth: 296),
      insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
      backgroundColor: colors.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 12,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: colors.border),
        borderRadius: BorderRadius.circular(22),
      ),
      child: SingleChildScrollView(
        primary: false,
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              compactTimeLabel(context),
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: colors.primaryText,
              ),
            ),
            const SizedBox(height: 10),
            Offstage(offstage: _typing, child: _wheels(context)),
            if (_typing)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: TextField(
                  key: const Key('quick-add-time-input'),
                  controller: _input,
                  autofocus: true,
                  textAlign: TextAlign.center,
                  keyboardType: TextInputType.datetime,
                  textInputAction: TextInputAction.done,
                  style: AppTheme.monoTextStyle.copyWith(fontSize: 23),
                  onChanged: (_) => setState(() {}),
                  onSubmitted: (_) => _confirm(),
                  decoration: InputDecoration(
                    hintText: 'HH:mm',
                    errorText: _value == null ? material.invalidTimeLabel : null,
                  ),
                ),
              ),
            const SizedBox(height: 14),
            Row(
              children: [
                IconButton(
                  tooltip: _typing ? l10n.pickerTimeWheels : l10n.pickerEnterTime,
                  onPressed: _toggleInput,
                  icon: Icon(LucideIcons.clock, color: colors.secondaryText),
                ),
                Expanded(
                  child: Wrap(
                    alignment: WrapAlignment.end,
                    spacing: 6,
                    children: [
                      TextButton(
                        style: TextButton.styleFrom(
                          foregroundColor: colors.secondaryText,
                        ),
                        onPressed: () => Navigator.of(context).pop(),
                        child: Text(l10n.commonCancel),
                      ),
                      TextButton(
                        key: const Key('quick-add-time-confirm'),
                        style: TextButton.styleFrom(foregroundColor: colors.accent),
                        onPressed: _value == null ? null : _confirm,
                        child: Text(material.okButtonLabel),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _wheels(BuildContext context) {
    final colors = context.appColors;
    return SizedBox(
      height: 196,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Container(
            height: 40,
            margin: const EdgeInsets.symmetric(horizontal: 8),
            decoration: BoxDecoration(
              color: colors.surfaceTint,
              borderRadius: BorderRadius.circular(10),
            ),
          ),
          Row(
            textDirection: TextDirection.ltr,
            children: [
              _wheel(context, hour: true),
              SizedBox(
                width: 18,
                child: Text(
                  ':',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    color: colors.primaryText,
                  ),
                ),
              ),
              _wheel(context, hour: false),
            ],
          ),
          for (final top in [true, false])
            Positioned(
              left: 0,
              right: 0,
              top: top ? 0 : null,
              bottom: top ? null : 0,
              height: 64,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: top ? Alignment.topCenter : Alignment.bottomCenter,
                      end: top ? Alignment.bottomCenter : Alignment.topCenter,
                      colors: [colors.surface, colors.surface.withValues(alpha: 0)],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _wheel(BuildContext context, {required bool hour}) {
    final colors = context.appColors;
    final material = MaterialLocalizations.of(context);
    final controller = hour ? _hours : _minutes;
    final focus = hour ? _hourFocus : _minuteFocus;
    final count = hour ? 24 : 60;
    final selected = hour ? _time.hour : _time.minute;
    String number(int index) => index.toString().padLeft(2, '0');

    void setPending(int? index) {
      if (hour) {
        _pendingHour = index;
      } else {
        _pendingMinute = index;
      }
    }

    void update(int index) {
      _time = hour
          ? _time.replacing(hour: index)
          : _time.replacing(minute: index);
    }

    void select(int index) {
      if (!controller.hasClients) return;
      // Confirm can run before the wheel reaches the tapped item.
      setState(() {
        setPending(index);
        update(index);
      });
      final duration = AppMotion.duration(context, AppMotion.hover);
      if (duration == Duration.zero) {
        controller.jumpToItem(index);
      } else {
        controller.animateToItem(
          index,
          duration: duration,
          curve: AppMotion.curve,
        );
      }
    }

    void step(int delta) {
      final current = hour ? _time.hour : _time.minute;
      select((current + delta).clamp(0, count - 1));
    }

    void onChanged(int index) {
      final pending = hour ? _pendingHour : _pendingMinute;
      if (pending != null && index != pending) return;
      setPending(null);
      if ((hour ? _time.hour : _time.minute) != index) {
        setState(() => update(index));
      }
    }

    final wheel = ListWheelScrollView.useDelegate(
      controller: controller,
      itemExtent: 40,
      physics: const FixedExtentScrollPhysics(),
      onSelectedItemChanged: onChanged,
      childDelegate: ListWheelChildBuilderDelegate(
        childCount: count,
        builder: (context, index) {
          final active = selected == index;
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => select(index),
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  number(index),
                  style: AppTheme.monoTextStyle.copyWith(
                    fontSize: active ? 23 : 20,
                    fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                    color: active ? colors.primaryText : colors.secondaryText,
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
    return Expanded(
      child: Focus(
        focusNode: focus,
        onKeyEvent: (_, event) {
          if (event is KeyUpEvent) return KeyEventResult.ignored;
          final key = event.logicalKey;
          if (key == LogicalKeyboardKey.arrowUp ||
              key == LogicalKeyboardKey.arrowDown) {
            step(key == LogicalKeyboardKey.arrowDown ? 1 : -1);
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: Semantics(
          excludeSemantics: true,
          slider: true,
          label: hour
              ? material.timePickerHourLabel
              : material.timePickerMinuteLabel,
          value: number(selected),
          increasedValue: selected < count - 1 ? number(selected + 1) : null,
          decreasedValue: selected > 0 ? number(selected - 1) : null,
          onIncrease: selected < count - 1 ? () => step(1) : null,
          onDecrease: selected > 0 ? () => step(-1) : null,
          child: Listener(
            onPointerDown: (_) => focus.requestFocus(),
            child: NotificationListener<ScrollNotification>(
              onNotification: (notification) {
                if (notification is ScrollEndNotification ||
                    (notification is UserScrollNotification &&
                        notification.direction != ScrollDirection.idle)) {
                  setPending(null);
                  if (controller.hasClients) onChanged(controller.selectedItem);
                }
                return false;
              },
              child: wheel,
            ),
          ),
        ),
      ),
    );
  }
}
