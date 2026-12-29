import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter/services.dart';
import 'package:shadcn_ui/shadcn_ui.dart' show LucideIcons;
import 'package:pomodoist/domain/models/settings/bottom_navigation_preferences.dart';
import 'package:pomodoist/ui/core/localization/app_l10n.dart';
import 'package:pomodoist/ui/core/themes/app_motion.dart';
import 'package:pomodoist/ui/core/themes/app_theme.dart';
import 'package:pomodoist/ui/core/widgets/bottom_navigation_destination.dart';
import 'package:pomodoist/ui/core/widgets/bottom_navigation_layout.dart';
import 'package:pomodoist/ui/core/widgets/bottom_panel_surface.dart';
import 'package:pomodoist/ui/onboarding/widgets/learning_tour_overlay.dart';

/// The shell and settings preview use the same navigation geometry.
class AppBottomNavigation extends StatelessWidget {
  const AppBottomNavigation({
    required this.preferences,
    required this.selected,
    required this.onSelected,
    this.preview = false,
    this.onEditRequested,
    this.onMoreRequested,
    this.editing = false,
    this.enabled = true,
    this.onReorder,
    super.key,
  });

  final BottomNavigationPreferences preferences;
  final BottomNavigationDestination? selected;
  final ValueChanged<BottomNavigationDestination> onSelected;
  final bool preview;
  final ValueChanged<BottomNavigationDestination>? onEditRequested;
  final VoidCallback? onMoreRequested;
  final bool editing;
  final bool enabled;
  final void Function(int from, int to)? onReorder;

  @override
  Widget build(BuildContext context) {
    final destinations = preferences.destinations;
    if (destinations.isEmpty) return const SizedBox.shrink();
    if (editing) return _editingPanel(context);
    return _fixedPanel(context);
  }

  Widget _fixedPanel(BuildContext context) {
    final allDestinations = preferences.destinations;
    final hasMore = allDestinations.length > 5;
    final destinations = (hasMore ? allDestinations.take(4) : allDestinations)
        .toList(growable: false);
    final overflow = hasMore
        ? allDestinations.skip(4).toList(growable: false)
        : const <BottomNavigationDestination>[];
    final labelsBelow = preferences.style == BottomNavigationStyle.labels;
    final moreSelected = overflow.contains(selected);
    final count = destinations.length + (hasMore ? 1 : 0);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = math.min(
          math.max(count * 56.0, constraints.maxWidth - 36),
          constraints.maxWidth - 24,
        );
        return Align(
          heightFactor: 1,
          child: SizedBox(
            width: width + 36,
            child: BottomPanelSurface(
              bottomSpacing: preview ? 0 : 12,
              trackClearance: !preview,
              child: Padding(
                padding: const EdgeInsets.all(5),
                child: SizedBox(
                  height: labelsBelow ? 66 : 48,
                  child: Row(
                    children: [
                      for (final destination in destinations)
                        Expanded(
                          child: _FixedNavigationItem(
                            destination: destination,
                            selected: destination == selected,
                            labelsBelow: labelsBelow,
                            onTap: () => onSelected(destination),
                            onEdit: !preview &&
                                    enabled &&
                                    onEditRequested != null
                                ? () => onEditRequested!(destination)
                                : null,
                          ),
                        ),
                      if (hasMore)
                        Expanded(
                          child: _FixedMoreItem(
                            selected: moreSelected,
                            labelsBelow: labelsBelow,
                            onTap: onMoreRequested,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _editingPanel(BuildContext context) {
    final destinations = preferences.destinations;
    final colors = context.appColors;
    return LayoutBuilder(
      builder: (context, constraints) {
        final available = math.max(
          destinations.length * 48.0,
          constraints.maxWidth - 36,
        );
        final width = destinations.length >= 4
            ? available
            : math.min(available, destinations.length * 56.0);
        final itemWidth = width / destinations.length;
        Widget button(BottomNavigationDestination destination) => Tooltip(
          message: destination.label(context),
          child: SizedBox(
            width: itemWidth,
            height: 48,
            child: Material(
              color: destination == selected
                  ? colors.accentTint
                  : colors.surface,
              borderRadius: BorderRadius.circular(8),
              child: InkWell(
                onTap: enabled ? () => onSelected(destination) : null,
                borderRadius: BorderRadius.circular(8),
                child: Semantics(
                  label: destination.label(context),
                  selected: destination == selected,
                  child: ExcludeSemantics(
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        Icon(
                          destination.icon,
                          size: 22,
                          color: destination == selected
                              ? colors.accent
                              : colors.secondaryText,
                        ),
                        PositionedDirectional(
                          top: 2,
                          end: 2,
                          child: Icon(
                            LucideIcons.gripVertical,
                            size: 10,
                            color: colors.secondaryText,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        final panel = SizedBox(
          width: width + 36,
          child: BottomPanelSurface(
            bottomSpacing: preview ? 0 : 12,
            trackClearance: !preview,
            child: Padding(
              padding: const EdgeInsets.all(5),
              child: Row(
                children: [
                  for (var index = 0; index < destinations.length; index++)
                    DragTarget<BottomNavigationDestination>(
                      onWillAcceptWithDetails: (details) =>
                          enabled &&
                          onReorder != null &&
                          details.data != destinations[index],
                      onAcceptWithDetails: (details) => onReorder?.call(
                        destinations.indexOf(details.data),
                        index,
                      ),
                      builder: (context, candidates, rejected) => DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color:
                                candidates.isNotEmpty ||
                                    destinations[index] == selected
                                ? colors.accent
                                : Colors.transparent,
                          ),
                        ),
                        child: Draggable<BottomNavigationDestination>(
                          data: destinations[index],
                          axis: Axis.horizontal,
                          maxSimultaneousDrags: enabled && onReorder != null
                              ? 1
                              : 0,
                          onDragStarted: () => onSelected(destinations[index]),
                          feedback: button(destinations[index]),
                          childWhenDragging: Opacity(
                            opacity: .35,
                            child: button(destinations[index]),
                          ),
                          child: button(destinations[index]),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
        return Align(
          heightFactor: 1,
          child: width + 36 > constraints.maxWidth
              ? SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: panel,
                )
              : panel,
        );
      },
    );
  }
}

class _FixedNavigationItem extends StatelessWidget {
  const _FixedNavigationItem({
    required this.destination,
    required this.selected,
    required this.labelsBelow,
    required this.onTap,
    this.onEdit,
  });

  final BottomNavigationDestination destination;
  final bool selected;
  final bool labelsBelow;
  final VoidCallback onTap;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final color = selected
        ? context.appColors.accent
        : context.appColors.secondaryText;
    final label = destination.label(context);
    final button = SizedBox.square(
      dimension: 44,
      child: Material(
        color: selected ? context.appColors.accentTint : Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          onLongPress: onEdit,
          child: Center(child: Icon(destination.icon, size: 23, color: color)),
        ),
      ),
    );
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: Tooltip(
        message: label,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            button,
            if (labelsBelow)
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: color,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _FixedMoreItem extends StatelessWidget {
  const _FixedMoreItem({
    required this.selected,
    required this.labelsBelow,
    required this.onTap,
  });

  final bool selected;
  final bool labelsBelow;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected
        ? context.appColors.accent
        : context.appColors.secondaryText;
    final label = Localizations.localeOf(context).languageCode == 'zh'
        ? '更多'
        : 'More';
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: Tooltip(
        message: label,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SizedBox.square(
              dimension: 44,
              child: Material(
                color: selected
                    ? context.appColors.accentTint
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(14),
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: onTap,
                  child: Center(
                    child: Icon(LucideIcons.ellipsis, size: 23, color: color),
                  ),
                ),
              ),
            ),
            if (labelsBelow)
              Text(
                label,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: color,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _DestinationButton extends StatelessWidget {
  const _DestinationButton({
    required this.destination,
    required this.selected,
    required this.showBackground,
    required this.labelProgress,
    required this.labelsBelow,
    required this.textStyle,
    required this.onTap,
    this.onEdit,
  });

  final BottomNavigationDestination destination;
  final bool selected;
  final bool showBackground;
  final double labelProgress;
  final bool labelsBelow;
  final TextStyle textStyle;
  final VoidCallback onTap;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final label = destination.label(context);
    final foreground = selected ? colors.accent : colors.secondaryText;
    final text = Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: textStyle.copyWith(color: foreground),
      textAlign: TextAlign.center,
    );
    final icon = Icon(destination.icon, size: 22, color: foreground);
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      hint: onEdit == null ? null : context.l10n.bottomNavigationEditHint,
      customSemanticsActions: onEdit == null
          ? null
          : {
              CustomSemanticsAction(
                label: context.l10n.settingsBottomNavigationEdit,
              ): onEdit!,
            },
      child: Tooltip(
        message: label,
        excludeFromSemantics: true,
        child: AnimatedContainer(
          duration: AppMotion.duration(context, AppMotion.state),
          curve: AppMotion.curve,
          decoration: BoxDecoration(
            color: selected && showBackground
                ? colors.accentTint
                : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Material(
            color: Colors.transparent,
            child: CallbackShortcuts(
              bindings: onEdit == null
                  ? const {}
                  : {
                      const SingleActivator(
                        LogicalKeyboardKey.f10,
                        shift: true,
                      ): onEdit!,
                      const SingleActivator(LogicalKeyboardKey.contextMenu):
                          onEdit!,
                    },
              child: GestureDetector(
                onSecondaryTapDown: onEdit == null ? null : (_) => onEdit!(),
                child: InkWell(
                  onTap: onTap,
                  onLongPress: onEdit,
                  borderRadius: BorderRadius.circular(8),
                  child: ExcludeSemantics(
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: labelsBelow ? 2 : 4,
                        vertical: 6,
                      ),
                      child: labelsBelow
                          ? Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [icon, const SizedBox(height: 4), text],
                            )
                          : Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                icon,
                                Flexible(
                                  child: ClipRect(
                                    child: Align(
                                      alignment:
                                          AlignmentDirectional.centerStart,
                                      widthFactor: labelProgress,
                                      child: Opacity(
                                        opacity: labelProgress.clamp(0.0, 1.0),
                                        child: Padding(
                                          padding:
                                              const EdgeInsetsDirectional.only(
                                                start: 6,
                                              ),
                                          child: text,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
