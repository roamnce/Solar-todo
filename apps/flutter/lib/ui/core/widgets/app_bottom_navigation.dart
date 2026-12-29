import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart' show LucideIcons;
import 'package:pomodoist/domain/models/settings/bottom_navigation_preferences.dart';
import 'package:pomodoist/ui/core/themes/app_theme.dart';
import 'package:pomodoist/ui/core/widgets/bottom_navigation_destination.dart';
import 'package:pomodoist/ui/core/widgets/bottom_panel_surface.dart';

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
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final labelHeight = MediaQuery.textScalerOf(context).scale(14) + 6;
        final panelHeight = labelsBelow
            ? math.max(66.0, 44.0 + labelHeight + 4.0)
            : 48.0;
        return Align(
          heightFactor: 1,
          child: SizedBox(
            width: width,
            child: BottomPanelSurface(
              bottomSpacing: preview ? 0 : 12,
              trackClearance: !preview,
              child: Padding(
                padding: const EdgeInsets.all(5),
                child: SizedBox(
                  height: panelHeight,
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
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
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
              Flexible(
                fit: FlexFit.loose,
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: color,
                  ),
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
                borderRadius: BorderRadius.circular(12),
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: onTap,
                  child: Center(
                    child: Icon(LucideIcons.ellipsis, size: 23, color: color),
                  ),
                ),
              ),
            ),
            if (labelsBelow)
              Flexible(
                fit: FlexFit.loose,
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: color,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
